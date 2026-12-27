import Foundation
import Synchronization

/// The one place secrets are removed before anything is logged, stored as an event, exported or shown in a
/// bubble. Patterns cover common key shapes plus HQ's own launch and session tokens, registered at runtime.
public final class Redactor: Sendable {
    public static let replacement = "[redacted]"

    private let patterns: [NSRegularExpression]
    private let literals: Mutex<Set<String>>

    static let patternSources = [
        #"sk-ant-[A-Za-z0-9_\-]{16,}"#,
        #"\bsk-[A-Za-z0-9_\-]{20,}"#,
        #"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}"#,
        #"\bgithub_pat_[A-Za-z0-9_]{20,}"#,
        #"\bAKIA[0-9A-Z]{16}\b"#,
        #"\bxox[abprs]-[A-Za-z0-9\-]{10,}"#,
        #"\bAIza[0-9A-Za-z_\-]{35}\b"#,
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"#,
        #"(?i)\bbearer\s+[A-Za-z0-9._~+/\-]{20,}=*"#,
        #"(?i)\b(api[_-]?key|secret|password|passwd|access[_-]?token|auth[_-]?token)\b"#
            + #"(\s*[:=]\s*)["']?[^\s"',;]{8,}"#,
    ]

    /// How many patterns compiled; RedactorTests checks this equals `patternSources.count`.
    var compiledPatternCount: Int { patterns.count }

    public init(extraLiterals: Set<String> = []) {
        // The patterns are constants covered by RedactorTests; one that fails to compile is skipped, not fatal.
        patterns = Self.patternSources.compactMap { try? NSRegularExpression(pattern: $0) }
        literals = Mutex(extraLiterals.filter { $0.count >= 8 })
    }

    /// Registers a token HQ generated (launch or session token) so it is redacted wherever it appears.
    public func register(_ token: String) {
        guard token.count >= 8 else { return }
        literals.withLock { _ = $0.insert(token) }
    }

    public func forget(_ token: String) {
        literals.withLock { _ = $0.remove(token) }
    }

    public func redact(_ text: String) -> String {
        var result = text
        for literal in literals.withLock({ $0 }) where result.contains(literal) {
            result = result.replacingOccurrences(of: literal, with: Self.replacement)
        }
        for pattern in patterns {
            let range = NSRange(result.startIndex..., in: result)
            let template =
                pattern.numberOfCaptureGroups >= 2
                ? "$1$2\(Self.replacement)"
                : NSRegularExpression.escapedTemplate(
                    for: Self.replacement)
            result = pattern.stringByReplacingMatches(in: result, range: range, withTemplate: template)
        }
        return result
    }
}
