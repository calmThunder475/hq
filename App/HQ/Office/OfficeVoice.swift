import HQBuilding
import SwiftUI

/// What VoiceOver says by itself about the office: only that someone waits for the owner, is stuck, or has finished
/// (plan, "Accessibility"). Everything else is there to be read, not announced.
struct OfficeVoice {
    private var marks: [String: Doing.Mark]?
    private var finished: Set<OfficeScene.Finish> = []

    /// The sentences for what changed since the last look. The first look says nothing.
    mutating func news(_ doing: [String: Doing], _ finishes: [OfficeScene.Finish], name: (String) -> String)
        -> [String]
    {
        let now = doing.compactMapValues(\.mark).filter { $0.value == .waiting || $0.value == .stuck }
        let done = Set(finishes)
        defer { (marks, finished) = (now, done) }
        guard let before = marks else { return [] }
        let changed = now.filter { before[$0.key] != $0.value }.keys.sorted().map { id in
            "\(name(id)) \(now[id] == .stuck ? "is stuck" : "waits for you")"
        }
        return done.subtracting(finished).map(\.worker).sorted().map { "\(name($0)) is done" } + changed
    }
}

extension AppModel {
    /// Everyone's doing as the hall shows it, or by the same rules without a hall.
    var doing: [String: Doing] {
        if let stage = hall.stage { return stage.doing }
        guard let building else { return [:] }
        var day = OfficeDay()
        let now = Date(), isEvening = preferences.hours.isEvening(now, .current)
        let workers = building.workers.values.sorted { $0.id < $1.id }
        return day.update(scene, workers, evening: isEvening, now: now, perks: building.perks).doing
    }

    func speak() {
        let news = voice.news(doing, scene.finishes) { [names] in names[$0] ?? Roster[$0]?.label ?? $0 }
        guard !news.isEmpty else { return }
        AccessibilityNotification.Announcement(news.joined(separator: ". ")).post()
    }

    /// Space on someone: they pause, or go on.
    func togglePause(_ worker: String) {
        guard let now = inspector.now, inspector.employee == InspectorModel.staffID(worker) else { return }
        if now.canResume { resume(now) } else if now.canPause { pause(now) }
    }

    func setGrowth(_ rules: GrowthRules) {
        guard let office, building?.rules != rules else { return }
        Task {
            do { building = try await office.setGrowth(rules) } catch { notice = "That setting wasn't saved: \(error)" }
        }
    }
}
