import HQGit
import HQModel
import HQRuntime
import SwiftUI

/// A task's state, in the words of the design's table.
enum TaskWords {
    static func state(_ state: TaskState) -> String {
        switch state {
        case .planned: "Planned"
        case .working: "Working"
        case .inReview: "In review"
        case .done: "Done"
        case .blocked(let reason): blocked(reason)
        case .paused: "Paused"
        case .asleep: "Asleep until the limit resets"
        case .failed: "Failed"
        }
    }

    private static func blocked(_ reason: BlockReason) -> String {
        switch reason {
        case .budget: "Budget reached"
        case .hooks: "Hooks didn't load"
        case .git: "Stopped by a git problem"
        default: "Waiting for you"
        }
    }
}

/// How a run ended badly, and what to hand on.
struct CrashCard: View {
    let crash: CrashDetails
    @State private var isCopied = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("The last run ended badly").font(Theme.headline)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.brick)
                }
                DisclosureGroup("Last lines") {
                    ScrollView {
                        Text(lines).font(Theme.mono).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                }
                .font(Theme.label)
                Text(crash.logPath).font(Theme.mono).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(
                    .middle
                )
                .help("Session \(crash.sessionID)")
                Button(isCopied ? "Copied" : "Copy diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    isCopied = true
                }
                .help("The session, the log's place and its last lines, with secrets removed.")
                .accessibilityIdentifier("copy-crash")
            }
            .padding(4).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("crash-card")
    }

    private var lines: String { (crash.stderrTail + crash.lastLines).joined(separator: "\n") }
    private var text: String { "Session \(crash.sessionID)\nLog \(crash.logPath)\n\n\(lines)" }
}

struct FilesChanged: View {
    let files: [FileStat]
    @State private var showsAll = false
    private static let few = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(files.count == 1 ? "1 file changed" : "\(files.count) files changed").font(Theme.label)
                .foregroundStyle(Theme.textMuted)
            if showsAll {
                ScrollView { rows(files) }.frame(maxHeight: 160)
            } else {
                rows(Array(files.prefix(Self.few)))
            }
            if files.count > Self.few {
                Button(showsAll ? "Show fewer" : "Show all \(files.count)") { showsAll.toggle() }
                    .buttonStyle(TextButton()).font(Theme.label)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("files-changed")
    }

    private func rows(_ files: [FileStat]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(files, id: \.path) { file in
                HStack(spacing: 8) {
                    Text(file.path).lineLimit(1).truncationMode(.head).help(file.path)
                    Spacer(minLength: 4)
                    Text(Self.count(file)).foregroundStyle(Theme.textMuted)
                }
                .font(Theme.mono)
                .accessibilityElement(children: .combine)
            }
        }
    }

    static func count(_ file: FileStat) -> String {
        guard let added = file.added, let removed = file.removed else { return file.isNew ? "new" : "changed" }
        return "+\(added) −\(removed)"
    }
}

/// The run's log, newest at the bottom.
struct RunLog: View {
    let now: EmployeeNow

    var body: some View {
        if now.log.isEmpty {
            Text(now.isRunning ? "Starting…" : "Nothing in the log.")
                .font(Theme.body).foregroundStyle(Theme.textMuted).padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(now.log) { line in
                        Text(line.text)
                            .font(line.kind == .said ? Theme.body : Theme.mono)
                            .foregroundStyle(tint(line.kind))
                            .lineLimit(line.kind == .said ? 12 : 3)
                            .textSelection(.enabled)
                            .help(line.time.formatted(date: .omitted, time: .standard))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
            .frame(maxHeight: .infinity)
            .accessibilityIdentifier("run-log")
        }
    }

    private func tint(_ kind: LogLine.Kind) -> Color {
        switch kind {
        case .said: Theme.ink
        case .did, .ended: Theme.textMuted
        case .trouble: Theme.trouble
        }
    }
}

/// A word to the employee, Pause and Stop.
struct MessageBox: View {
    let model: AppModel
    let now: EmployeeNow
    let name: String

    private var inspector: InspectorModel { model.inspector }
    private var draft: Binding<String> {
        Binding(
            get: { inspector.employee.flatMap { inspector.drafts[$0] } ?? "" },
            set: { if let id = inspector.employee { inspector.drafts[id] = $0 } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem = inspector.problem {
                Text(problem).font(Theme.label).foregroundStyle(Theme.trouble)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("inspector-problem")
            }
            if now.canWrite {
                TextField("Message \(name)…", text: draft, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(1...5)
                    .onSubmit(send)
                    .help("They stop, read it and go on with the same task.")
                    .accessibilityIdentifier("message-employee")
            }
            HStack {
                if now.canResume {
                    Button("Resume") { model.resume(now) }.accessibilityIdentifier("resume-task")
                } else if now.canPause {
                    Button("Pause") { model.pause(now) }.accessibilityIdentifier("pause-task")
                        .help("The run ends and goes on from there when you press Resume.")
                }
                if now.canStop {
                    Button("Stop") { model.stop(now) }.accessibilityIdentifier("stop-task")
                        .help("The run ends, and a card in your Inbox asks what happens to the task.")
                }
                Spacer()
                if now.canWrite {
                    Button("Send", action: send).disabled(draft.wrappedValue.trimmed.isEmpty)
                        .accessibilityIdentifier("send-message")
                }
            }
        }
        .padding(12)
        .overlay(alignment: .top) { Divider() }
    }

    private func send() {
        guard !draft.wrappedValue.trimmed.isEmpty else { return }
        model.send(draft.wrappedValue, about: now)
    }
}
