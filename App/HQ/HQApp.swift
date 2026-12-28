import AppKit
import HQRuntime
import SwiftUI

/// HQ's entry point: the main window, the other windows, the menu bar extra and the standard
/// menus.
@main
struct HQApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("HQ", id: "main") {
            MainWindow(model: delegate.model)
                .environment(delegate.model)
                .frame(minWidth: 900, minHeight: 600)
                .task { await delegate.model.launch() }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            ViewCommands(model: delegate.model)
            CommandGroup(replacing: .newItem) {
                Button("New goal…") { delegate.model.showNewGoal = true }
                    .keyboardShortcut("n")
            }
            CommandGroup(replacing: .appInfo) {
                Button("About HQ") { BuildInfo.showAbout() }
                Button("Readiness…") { delegate.model.showReadiness = true }
            }
            CommandGroup(after: .help) {
                Button("Run demo goal") { delegate.model.runDemo() }
                Button("Copy diagnostics") { delegate.model.copyDiagnostics() }
            }
        }

        Window("Staff", id: "staff") {
            StaffWindow(model: delegate.model)
                .environment(delegate.model)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 980, height: 680)
        .keyboardShortcut("s", modifiers: [.command, .shift])

        Window("Watch wall", id: "watch") {
            WatchWall(model: delegate.model).frame(minWidth: 640, minHeight: 480)
                .environment(delegate.model)
        }
        .defaultSize(width: 1200, height: 800)
        .keyboardShortcut("w", modifiers: [.command, .option])

        WindowGroup("Report", id: ReportWindow.id, for: String.self) { goal in
            ReportWindow(model: delegate.model, goal: goal.wrappedValue ?? "")
                .frame(minWidth: 480, minHeight: 360)
        }
        .defaultSize(width: 720, height: 760)
        .commandsRemoved()

        Settings {
            TabView {
                Tab("General", systemImage: "gearshape") { GeneralSettings(model: delegate.model) }
                Tab("Approvals", systemImage: "checklist") { ApprovalSettings(model: delegate.model) }
                Tab("Office", systemImage: "building.2") { OfficeSettings(model: delegate.model) }
                Tab("Models", systemImage: "cpu") { ModelsSettings(model: delegate.model) }
                Tab("Usage", systemImage: "chart.bar") { UsageSettings(model: delegate.model) }
                Tab("Night shift", systemImage: "moon") { TrainingSettings(model: delegate.model) }
                Tab("Handbook", systemImage: "book") { HandbookSettings(model: delegate.model) }
                Tab("Self-test", systemImage: "checkmark.shield") { SelfTestSettings(model: delegate.model) }
            }
        }

        MenuBarExtra {
            MenuBarContent(model: delegate.model)
        } label: {
            MenuBarLabel(model: delegate.model)
        }
    }
}

/// Owns the model so a notification action that launched HQ reaches it before any window exists.
final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor let model = AppModel()

    @MainActor func applicationWillFinishLaunching(_ notification: Notification) {
        model.notifier.becomeDelegate()
    }

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await model.launch() }
    }

    @MainActor func applicationWillTerminate(_ notification: Notification) {
        model.shutDown()
    }
}

enum OfficeStatus {
    static let quiet = "Office is quiet"
}
