import Foundation
import HQOrchestrator

extension Office {
    /// "HQ found 2 documents that were never saved …", for goals an older HQ left half done (trial finding 25).
    static func notice(of repairs: [GoalRepair]) -> OwnerNotice? {
        guard !repairs.isEmpty else { return nil }
        let lines = repairs.map { repair -> String in
            let saved = repair.saved.isEmpty ? "" : " HQ saved \(repair.saved.formatted()) from the team's own words."
            let again = repair.again.isEmpty ? "" : " Done again: \(repair.again.formatted())."
            let fresh = repair.restarted.isEmpty ? "" : " Starting afresh: \(repair.restarted.formatted())."
            return "“\(repair.title)” was missing documents an older HQ never saved.\(saved)\(again)\(fresh)"
        }
        return OwnerNotice(id: "repair", text: lines.joined(separator: "\n"))
    }

    /// Closes one of the office's own notices; false when it isn't one of them.
    public func dismissNotice(_ id: String) -> Bool {
        if repairNotice?.id == id {
            repairNotice = nil
        } else if gstackNotice?.id == id {
            gstackNotice = nil
        } else if selfTestNotice?.id == id {
            selfTestNotice = nil
        } else if historyNotice?.id == id {
            historyNotice = nil
        } else {
            return false
        }
        return true
    }

    /// The office's own notices, newest worry first.
    public var notices: [OwnerNotice] {
        [selfTestNotice, brainNotice, repairNotice, gstackNotice, historyNotice].compactMap { $0 }
    }
}
