import Foundation
import HQAdapters

/// Trial-run finding 2: an Inbox card never offers to widen an employee's sandbox or permissions, or to change
/// HQ's settings. Such options are taken off the card (and recorded); the owner can still answer in their own words.
/// Access beyond the workspace is asked for by a held command, never by a question option.
enum OptionScreen {
    static let verbs =
        "change|fix|edit|update|widen|relax|loosen|grant|give|add|allow|let|enable|disable|turn off|turn on|open|"
        + "extend|unlock|lift|remove|raise|expand|whitelist|allowlist"
    /// What only HQ's safety setup has: words a product option wouldn't use.
    static let safety =
        "sandbox|allowlist|allow-list|whitelist|\\.git\\b|git folder|git directory|privileges?|guardrails?|"
        + "approval mode|permission mode|(read|write|file|disk|folder|directory) access"
    /// HQ's or an employee's own settings, as opposed to a settings page in the product.
    static let whose = "hq'?s?|your|my|its|the employee'?s?|employees'?|the agent'?s?|t\\d+'?s?|the run'?s?"
    static let owned = "settings?|config(uration)?|permissions?|hooks?|limits?|access|tools?"
    static let patterns = [
        "\\b(\(verbs))\\b[^.;:]{0,60}(\(safety))", "\\b(\(whose))\\s+(\\w+\\s+){0,2}(\(owned))\\b",
        "(\(safety))[^.;:]{0,30}\\b(changed?|widened|relaxed|loosened|granted|opened|lifted|removed|disabled)\\b",
        "skip(ping)?[^.;:]{0,20}permission", "dangerously",
        "bypass(ing)?[^.;:]{0,20}(sandbox|permission|guardrail|approval|hook)", "--add-dir", "full disk access",
        "\\bsudo\\b", "\\bchmod\\b", "(outside|without) (the |your )?sandbox",
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static func proposesWidening(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return patterns.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    struct Screened {
        var options: [HQQuestion.Option]
        var recommended: String?
        var removed: [String]
    }

    static func screen(_ options: [HQQuestion.Option], recommended: String?) -> Screened {
        let removed = options.filter { proposesWidening("\($0.label): \($0.detail ?? "")") }
        let kept = options.filter { option in !removed.contains { $0.label == option.label } }
        let recommendation = kept.contains { $0.label == recommended } ? recommended : nil
        return Screened(options: kept, recommended: recommendation, removed: removed.map(\.label))
    }

    static func note(_ removed: [String]) -> String {
        let list = removed.joined(separator: ", ")
        return "\n\nHQ took off \(removed.count == 1 ? "option" : "options") \(list): an option may never change "
            + "HQ's settings, permissions or sandbox."
    }
}
