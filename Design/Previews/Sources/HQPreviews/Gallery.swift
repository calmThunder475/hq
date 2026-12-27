// The list of previews the render tool writes out (same views as the #Preview blocks).
import SwiftUI

public enum Gallery {
    @MainActor public static var all: [(String, AnyView)] {
        [
            ("art-a-studio-pods-16x24", AnyView(OfficeSampleView(spec: ArtDirection.a))),
            ("art-b-open-rows-16x32", AnyView(OfficeSampleView(spec: ArtDirection.b))),
            ("art-c-night-shift", AnyView(OfficeSampleView(spec: ArtDirection.c))),
            ("sprite-sheet", AnyView(SpriteSheetView())),
            ("roster", AnyView(RosterLineupView())),
            ("main-window", AnyView(MainWindowView())),
            ("inspector", AnyView(InspectorView())),
            ("task-board", AnyView(TaskBoardView())),
            ("inbox", AnyView(InboxView())),
            ("inbox-empty", AnyView(InboxView(empty: true))),
            ("report", AnyView(ReportView())),
            ("staff", AnyView(StaffView())),
        ]
    }
    public static let alsoDark: Set<String> = ["main-window", "task-board", "inbox", "report", "staff"]
}
