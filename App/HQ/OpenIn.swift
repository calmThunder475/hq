import AppKit
import HQRuntime
import SwiftUI

/// The apps a goal's files can be opened in; only the ones on this Mac are offered.
enum CodeEditor: String, CaseIterable, Identifiable {
    case xcode = "com.apple.dt.Xcode"
    case code = "com.microsoft.VSCode"
    case cursor = "com.todesktop.230313mzl4w4u92"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .xcode: "Xcode"
        case .code: "VS Code"
        case .cursor: "Cursor"
        }
    }

    typealias Finder = (String) -> URL?
    @MainActor static let onThisMac: Finder = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }

    static func installed(_ find: Finder) -> [CodeEditor] { allCases.filter { find($0.rawValue) != nil } }

    @MainActor func open(_ folder: URL) {
        guard let app = Self.onThisMac(rawValue) else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// Under a Report: its files in the owner's own apps.
struct OpenInButtons: View {
    let folder: URL
    var editors = CodeEditor.installed(CodeEditor.onThisMac)

    var body: some View {
        ForEach(editors) { editor in
            Button("Open in \(editor.title)") { editor.open(folder) }.accessibilityIdentifier("open-\(editor)")
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            .accessibilityIdentifier("show-in-finder")
    }
}

/// A Report in a window of its own (⌘O in Reports).
struct ReportWindow: View {
    static let id = "report"
    let model: AppModel
    let goal: String

    var body: some View {
        if let summary = model.goals.first(where: { $0.id == goal && $0.report != nil }) {
            ReportDetail(model: model, goal: summary, isAlone: true).navigationTitle(summary.title)
        } else {
            ContentUnavailableView("This Report isn't here any more.", systemImage: "doc.text")
        }
    }
}
