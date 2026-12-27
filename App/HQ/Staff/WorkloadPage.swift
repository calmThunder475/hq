import Charts
import HQCompany
import HQModel
import HQRuntime
import SwiftUI

/// How busy each department was over the last 24 hours, and each project's share of the working slots.
struct WorkloadPage: View {
    let page: StaffPage
    let setPriority: (ProjectPriority, Project) -> Void
    var now = Date()

    /// The most at once in one half hour.
    struct Slice: Identifiable, Equatable {
        let start: Date
        var working: Int
        var ready: Int
        var id: Date { start }
        var end: Date { start.addingTimeInterval(WorkloadPage.half) }
    }

    nonisolated static let half: TimeInterval = 1800

    static func slices(_ load: [StaffPage.Load], _ department: HQModel.Department) -> [Slice] {
        let mine = load.filter { $0.department == department }
        return Dictionary(grouping: mine) { floor($0.time.timeIntervalSince1970 / half) * half }
            .sorted { $0.key < $1.key }.map { start, all in
                Slice(
                    start: Date(timeIntervalSince1970: start), working: all.map(\.working).max() ?? 0,
                    ready: all.map(\.ready).max() ?? 0)
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if page.load.isEmpty {
                ContentUnavailableView(
                    page.workedThisWeek ? "No work in the last 24 hours." : "No work this week.",
                    systemImage: "chart.bar"
                )
                .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                chart
            }
            Divider()
            projects
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: some View {
        let all = HQModel.Department.allCases.map { ($0, Self.slices(page.load, $0)) }.filter { !$0.1.isEmpty }
        let most = all.flatMap(\.1).map { max($0.working, $0.ready) }.max() ?? 1
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("The last 24 hours").font(Theme.section)
                Text("Tasks at once, the most in each half hour").font(Theme.label).foregroundStyle(Theme.textMuted)
                HStack(spacing: 12) {
                    key("Working, above the line", Theme.fern)
                    key("Waiting for a free person or slot, below the line", Theme.textMuted)
                }
            }
            ForEach(all, id: \.0) { department, slices in
                DepartmentLoad(
                    title: department.title, slices: slices, most: max(most, 2), now: now,
                    isLast: department == all.last?.0)
            }
        }
        .accessibilityIdentifier("workload")
    }

    private func key(_ word: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(word).font(Theme.label)
        }
        .accessibilityElement(children: .combine)
    }

    private var projects: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Projects").font(Theme.section)
            Text(
                "A High project gets three turns at the working slots for a Normal one's two and a Low one's one."
            )
            .font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            ForEach(page.projects) { project in
                HStack {
                    Text(project.title).font(Theme.body)
                    Spacer()
                    PriorityPicker(priority: Binding(get: { project.priority }, set: { setPriority($0, project) }))
                        .accessibilityLabel("Priority of \(project.title)")
                }
                .frame(maxWidth: 420)
            }
        }
    }
}

/// One department's strip: its name and its busiest moment in words, then the bars.
struct DepartmentLoad: View {
    let title: String
    let slices: [WorkloadPage.Slice]
    let most: Int
    let now: Date
    let isLast: Bool
    @State private var pointed: Date?

    /// The end of the half hour that is running, so its bar fits.
    private var end: Date {
        let half = WorkloadPage.half
        return Date(timeIntervalSince1970: ceil(now.timeIntervalSince1970 / half) * half)
    }

    private var hit: WorkloadPage.Slice? {
        pointed.flatMap { time in slices.first { $0.start <= time && time < $0.end } }
    }

    private var words: String {
        if let hit {
            return
                "\(hit.start.formatted(date: .omitted, time: .shortened)): \(hit.working) working, \(hit.ready) waiting"
        }
        return "Most: \(slices.map(\.working).max() ?? 0) working, \(slices.map(\.ready).max() ?? 0) waiting"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.headline)
                Text(words).font(Theme.label).foregroundStyle(Theme.textMuted).monospacedDigit()
            }
            .frame(width: 210, alignment: .leading)
            Chart {
                ForEach(slices) { slice in
                    bar(slice, 0, slice.working, Theme.fern)
                    bar(slice, 0, -slice.ready, Theme.textMuted)
                }
                RuleMark(y: .value("Line", 0)).lineStyle(StrokeStyle(lineWidth: 1)).foregroundStyle(Theme.separator)
            }
            .chartXScale(domain: end.addingTimeInterval(-24 * 3600)...end)
            .chartYScale(domain: -most...most)
            .chartYAxis {
                AxisMarks(values: [-most, 0, most]) { value in
                    AxisGridLine().foregroundStyle(Theme.separator)
                    if value.as(Int.self) != 0 {
                        AxisValueLabel { Text("\(abs(value.as(Int.self) ?? 0))").font(Theme.label) }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine().foregroundStyle(Theme.separator)
                    if isLast { AxisValueLabel(format: .dateTime.hour().minute()) }
                }
            }
            .chartXSelection(value: $pointed)
            .frame(height: isLast ? 78 : 62)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title). \(words)")
    }

    /// Two points narrower than its half hour, so neighbours never touch.
    private func bar(_ slice: WorkloadPage.Slice, _ from: Int, _ until: Int, _ color: Color) -> some ChartContent {
        RectangleMark(
            xStart: .value("From", slice.start.addingTimeInterval(150)),
            xEnd: .value("To", slice.end.addingTimeInterval(-150)), yStart: .value("Tasks", from),
            yEnd: .value("Tasks", until)
        )
        .foregroundStyle(color)
    }
}

struct PriorityPicker: View {
    @Binding var priority: ProjectPriority

    var body: some View {
        Picker("Priority", selection: $priority) {
            Text("High").tag(ProjectPriority.high)
            Text("Normal").tag(ProjectPriority.normal)
            Text("Low").tag(ProjectPriority.low)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
}

/// The New goal sheet's project: one there is, or a new one, and its priority.
struct ProjectPicker: View {
    let projects: [Project]
    @Binding var project: Project
    @Binding var isNew: Bool
    private static let new = "\u{0}new"

    private var choice: Binding<String> {
        Binding {
            isNew ? Self.new : project.name
        } set: { name in
            isNew = name == Self.new
            project = projects.first { $0.name == name } ?? Project(name: isNew ? "" : name)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Project", selection: choice) {
                    if projects.isEmpty { Text("General").tag(Project.general) }
                    ForEach(projects) { Text($0.title).tag($0.name) }
                    Divider()
                    Text("New project…").tag(Self.new)
                }
                .fixedSize()
                .accessibilityIdentifier("goal-project")
                Spacer()
                Text("Priority").fixedSize().font(Theme.body)
                PriorityPicker(priority: $project.priority)
                    .help("A project's priority decides its share of the working slots.")
                    .accessibilityLabel("Priority of the project")
            }
            if isNew {
                TextField("Project name", text: Binding(get: { project.name }, set: { rename($0) }))
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("project-name")
            }
        }
    }

    private func rename(_ name: String) { project = Project(name: name, priority: project.priority) }
}
