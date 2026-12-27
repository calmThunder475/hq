import CoreGraphics
import HQBuilding
import HQScene
import SwiftUI

/// The office's words and symbols: the same ones over the scene, in the list, on the employee card and for VoiceOver.
enum OfficeWords {
    /// The name the owner gave, or the role.
    static func name(of worker: Worker, in names: [String: String]) -> String {
        names[worker.id] ?? Roster[worker.role]?.label ?? worker.role
    }

    static func zone(_ id: String, in building: Building) -> String {
        switch id {
        case "build": "Engineering, build and DevOps"
        case "quality": "Engineering, quality and security"
        default: building.department(of: id)?.title ?? "Spare bay"
        }
    }

    static func symbol(of zone: String, in building: Building) -> String {
        if zone == "quality" { return "checkmark.shield" }
        switch building.department(of: zone) {
        case .leadership: return "flag"
        case .product: return "checklist"
        case .design: return "paintbrush"
        case .engineering: return "chevron.left.forwardslash.chevron.right"
        case .data: return "chart.bar"
        case .business: return "briefcase"
        case .marketing: return "megaphone"
        case .people: return "person.2"
        case nil: return "square.dashed"
        }
    }

    /// "Engineering, 3 working, 1 waiting for you."
    static func summary(_ badge: ZoneBadge, in building: Building) -> String {
        let working = badge.busy - badge.waiting
        let waiting = badge.waiting > 0 ? ", \(badge.waiting) waiting for you" : ""
        return "\(zone(badge.id, in: building)), \(working) working\(waiting)"
    }

    struct Status: Equatable {
        let word: String
        let symbol: String
        var tint = Theme.textMuted
    }

    static func status(_ doing: Doing?) -> Status {
        if let mark = doing?.mark { return status(mark) }
        if case .visiting? = doing?.place, doing?.action == .talk {
            return working("Asking the CEO", "bubble.left.fill")
        }
        if let action = doing?.action, let busy = busy[action] { return busy }
        return Status(word: doing?.place == .home ? "Gone home" : "Free", symbol: "circle")
    }

    private static func status(_ mark: Doing.Mark) -> Status {
        switch mark {
        case .waiting: Status(word: "Waiting for you", symbol: "exclamationmark.circle.fill", tint: Theme.lamp)
        case .stuck: Status(word: "Stuck", symbol: "exclamationmark.triangle.fill", tint: Theme.brick)
        case .asleep: Status(word: "Asleep until the limit resets", symbol: "moon.zzz.fill", tint: Theme.info)
        case .unknown: Status(word: "Unknown", symbol: "questionmark.circle")
        }
    }

    private static func working(_ word: String, _ symbol: String = "circle.fill") -> Status {
        Status(word: word, symbol: symbol, tint: Theme.fern)
    }

    /// Anything that isn't here is someone without a task.
    private static let busy: [Doing.Action: Status] = [
        .type: working("Writing"), .read: working("Reading"), .think: working("Thinking"),
        .still: working("Working"), .talk: working("In a meeting", "person.2.fill"),
        .listen: working("In a meeting", "person.2.fill"), .learn: working("In training", "book.fill"),
        .sitBack: Status(word: "Paused", symbol: "pause.circle"),
        .look: Status(word: "Looking at an error", symbol: "eye"),
    ]
}
