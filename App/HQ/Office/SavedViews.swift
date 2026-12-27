import Foundation
import HQScene

/// A view of the office the owner saved with a name (⌘D). It appears in Go to.
struct SavedView: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var pose: Camera.Pose

    static let key = "office.views"

    static func load(from defaults: UserDefaults) -> [SavedView] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([SavedView].self, from: $0) } ?? []
    }

    static func save(_ views: [SavedView], to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(views), forKey: key)
    }
}

extension AppModel {
    /// Saves what the camera shows now. The same name replaces the older view.
    func saveView(named name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let pose = hall.pose else { return }
        savedViews.removeAll { $0.name == name }
        savedViews.append(SavedView(name: name, pose: pose))
    }

    /// The name offered for a new saved view: where the owner is.
    var suggestedViewName: String {
        guard hall.view != .overview, let place = hall.stage?.whereabouts else {
            return "View \(savedViews.count + 1)"
        }
        return place
    }
}
