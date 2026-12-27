import AppKit
import HQRuntime
import SwiftUI

/// Which HQ this is (trial finding 25): fixes reach the owner only with a new build, so the app says when it was
/// built and from which commit. A build step writes `Build.txt`: the commit on the first line, the time on the next.
struct BuildInfo: Equatable {
    var version: String
    var commit: String?
    var built: Date?

    static let current: BuildInfo = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let text = Bundle.main.url(forResource: "Build", withExtension: "txt").flatMap {
            try? String(contentsOf: $0, encoding: .utf8)
        }
        return BuildInfo(version: version, text: text ?? "")
    }()

    init(version: String, text: String) {
        self.version = version
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        commit = lines.first.map(String.init).flatMap { $0.isEmpty ? nil : $0 }
        built = lines.dropFirst().first.flatMap { TimeInterval($0) }.map { Date(timeIntervalSince1970: $0) }
    }

    /// "Built 24 Dec 2026 at 10:40 from commit 40d39ef".
    var line: String {
        guard let built else { return "Build time unknown" }
        return "Built \(built.formatted(date: .abbreviated, time: .shortened))"
            + (commit.map { " from commit \($0)" } ?? "")
    }

    /// HQ → About HQ.
    @MainActor static func showAbout() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let credits = NSAttributedString(
            string: current.line,
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .paragraphStyle: style,
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        // This copy's own icon: by name, macOS may take the icon of another HQ on this Mac.
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits, .version: "", .applicationIcon: icon])
        NSApp.activate()
    }
}

/// Settings → General: the web, and which build this is.
struct GeneralSettings: View {
    let model: AppModel
    var build = BuildInfo.current
    @State private var keep = HistoryKeep.year

    var body: some View {
        Form {
            Section("This HQ") {
                LabeledContent("Version", value: build.version)
                Text(build.line).textSelection(.enabled).accessibilityIdentifier("build-line")
                Text("A fix made after that time isn't in it: quit HQ, build it again and open it.")
                    .font(Theme.label).foregroundStyle(Theme.textMuted)
            }
            Section("History") {
                Picker("Keep the history of finished goals for", selection: $keep) {
                    ForEach(HistoryKeep.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("history-keep")
                Text(
                    "Once a day, HQ moves older logs, notes and records to the Trash, with a copy you can read. The "
                        + "finished work, its Report and the usage numbers stay."
                )
                .font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { keep = model.office?.historyKeep ?? keep }
        .onChange(of: keep) {
            model.act("The setting couldn't be saved") { [keep] in try $0.setHistoryKeep(keep) }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }
}
