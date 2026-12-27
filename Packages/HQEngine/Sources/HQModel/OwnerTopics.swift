import Foundation

/// Finds the owner's topics in what employees and the CEO write (plan part 14, decision 305). It reads words, so it can
/// be wrong; it is made to err towards asking the owner. It is the second net: a tool call still meets the hook's rules.
public enum OwnerTopics {
    private static let patterns: [(DecisionTopic, [String])] = [
        (
            .money,
            [
                "\\b(buy|buying|purchase|purchasing|subscribe to|sign up for|pay for|paying for|spend)\\b",
                "\\b(paid|pro|premium|business) (plan|account|tier|version|subscription|licen[cs]e|api)\\b",
                "\\b(upgrade|raise)\\b.{0,30}\\b(plan|subscription|billing)\\b", "\\bextra usage\\b",
                "\\b(credit card|invoice|free trial)\\b",
            ]
        ),
        (
            .leavingOffice,
            [
                "\\b(git push|push(es|ed|ing)? (it |this |them |the \\w+ )?(to|up)\\b"
                    + ".{0,20}(remote|origin|github|gitlab))",
                "\\b(pull|merge) request\\b", "\\b(deploy|publish|tweet|go live)(s|es|ed|ing)?\\b",
                "\\b(send|e-?mail|message|dm|contact)(s|ing)?\\b.{0,40}\\b(customers?|users?|clients?|them|people|team|"
                    + "list|subscribers?|e-?mails?|newsletters?|messages?)\\b",
                "\\bpost(s|ing)? (it |this |them )?(on|to)\\b", "\\bupload(s|ing)?\\b.{0,30}\\bto\\b",
                "\\bsubmit(s|ting)?\\b.{0,30}\\b(app store|store|form)\\b",
            ]
        ),
        (
            .mainBranch,
            [
                "\\bmerg(e|es|ing)\\b.{0,40}\\b(main|master)\\b",
                "\\bcommit(s|ting)? (straight |directly )?(to|on) "
                    + "(the )?(main|master)\\b",
            ]
        ),
        (
            .irreversible,
            [
                "\\b(can'?t|cannot|can not) be undone\\b", "\\birreversibl[ey]\\b", "\\bpermanently\\b",
                "\\bforce[- ]push", "\\brm -rf\\b", "\\breset --hard\\b", "\\bdrop (the |a )?(table|database)\\b",
                "\\b(delete|erase|wipe|remove)(s|d)?\\b.{0,30}"
                    + "\\b(repo(sitory)?|branch(es)?|worktrees?|backups?|history|"
                    + "(your|user|customer|production) (data|files?)|database|account)\\b",
            ]
        ),
        (
            .permissions,
            [
                "\\b(passwords?|passphrases?|credentials?|secrets?|keychain|private keys?|api[- ]keys?)\\b",
                "\\b(access|auth|sign-in|session|api) tokens?\\b", "\\bsign(ing)? in (to|with) (your|the owner)",
                "\\bskip(ping)?\\b.{0,20}\\bpermissions?\\b", "\\bfull disk access\\b", "\\bsudo\\b",
            ]
        ),
        (
            .outsideWorkspace,
            [
                "\\boutside (of )?(the |your |my |its |this )?(workspace|worktree|repo(sitory)?|project|sandbox)\\b",
                "\\binstall(s|ing)?\\b.{0,40}\\b(globally|system-?wide|on (your|the|this) mac|with (home)?brew)\\b",
                "\\b(npm|pnpm|yarn) (i|install|add) (-g|--global)\\b", "\\bbrew install\\b",
                "\\b(your|the) (home|documents|desktop|downloads) folder\\b", "\\bsystem settings?\\b",
                "\\bconnect\\b.{0,20}\\bfolder\\b",
            ]
        ),
        (
            .licences,
            [
                "\\b(unclear|unknown|missing|no|which|what|whose|incompatible)\\b.{0,30}\\blicen[cs](e|es|ing)\\b",
                "\\blicen[cs](e|es|ing)\\b.{0,40}"
                    + "\\b(unclear|unknown|missing|allows?|permits?|forbids?|restrict\\w*)\\b",
                "\\b(a?gpl|non-?commercial)\\b",
            ]
        ),
        (
            .rules,
            [
                "\\bguardrails?\\b", "\\bhq'?s (own )?(rules?|settings?|limits?)\\b",
                "\\b(change|edit|update|rewrite|ignore|relax)\\b.{0,30}\\b(handbook|role cards?|house rules)\\b",
            ]
        ),
    ]

    private static let compiled: [(DecisionTopic, [NSRegularExpression])] = patterns.map { topic, list in
        (topic, list.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) })
    }

    /// The first of the owner's topics in `text`, or nil.
    public static func find(in text: String) -> DecisionTopic? {
        let plain = text.replacingOccurrences(of: "\u{2019}", with: "'")
        let range = NSRange(plain.startIndex..., in: plain)
        return compiled.first { _, list in list.contains { $0.firstMatch(in: plain, range: range) != nil } }?.0
    }

    /// As `find`, but a sentence that forbids something ("Don't deploy") isn't a request for it. For instructions to an
    /// employee, never for a question.
    public static func find(inInstructions text: String) -> DecisionTopic? {
        text.split(whereSeparator: { ".;\n".contains($0) }).lazy.filter { sentence in
            sentence.range(
                of: "\\b(don.?t|do not|never|no|without|not|nothing|instead of)\\b",
                options: [.regularExpression, .caseInsensitive]) == nil
        }.compactMap { find(in: String($0)) }.first
    }
}
