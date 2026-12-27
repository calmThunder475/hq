import Foundation

/// One piece of a shell word.
public indirect enum WordPart: Sendable, Equatable {
    /// Text as written; `quoted` text never globs.
    case literal(String, quoted: Bool)
    /// `$NAME` or `${NAME}`.
    case variable(String)
    /// `$(…)` or backticks, parsed.
    case substitution(ShellScript)
    /// An expansion HQ can't know statically: `$1`, `$?`, `${X:-y}`, `$((…))`.
    case dynamic(String)
}

public struct ShellWord: Sendable, Equatable {
    public var parts: [WordPart]

    /// The word as written, with expansions left in place, for messages.
    public var raw: String {
        parts.map { part in
            switch part {
            case .literal(let text, _): text
            case .variable(let name): "$\(name)"
            case .substitution: "$(…)"
            case .dynamic(let text): text
            }
        }.joined()
    }

    /// The text when the word has no expansions at all.
    public var plain: String? {
        var text = ""
        for part in parts {
            guard case .literal(let piece, _) = part else { return nil }
            text += piece
        }
        return text
    }

    public var substitutions: [ShellScript] {
        parts.compactMap { if case .substitution(let script) = $0 { script } else { nil } }
    }
}

public struct Redirect: Sendable, Equatable {
    /// `>`, `>>`, `<`, `&>`, `<<`, `<<<`, `>&` and so on, without the fd number.
    public var symbol: String
    /// The file, or nil for an fd duplication such as `2>&1` and for here-documents.
    public var target: ShellWord?
    /// An unquoted here-document's body may expand variables and substitutions.
    public var body: ShellWord?
}

public struct Assignment: Sendable, Equatable {
    public var name: String
    public var value: ShellWord
}

public struct SimpleCommand: Sendable, Equatable {
    public var assignments: [Assignment] = []
    public var words: [ShellWord] = []
    public var redirects: [Redirect] = []
    /// Its stdin is the previous command's stdout.
    public var pipedFrom = false
    /// Ended with a single `&`.
    public var background = false

    var isEmpty: Bool { assignments.isEmpty && words.isEmpty && redirects.isEmpty }
}

public struct ShellScript: Sendable, Equatable {
    public var commands: [SimpleCommand] = []
    /// Constructs HQ doesn't parse (subshells, process substitution, `case`); any of them sends the command to the
    /// Inbox.
    public var unsupported: [String] = []

    /// Every unsupported construct, nested substitutions included.
    public var allUnsupported: [String] {
        var found = unsupported
        for command in commands {
            let words =
                command.words + command.assignments.map(\.value) + command.redirects.compactMap(\.target)
                + command.redirects.compactMap(\.body)
            for script in words.flatMap(\.substitutions) { found += script.allUnsupported }
        }
        return found
    }
}

public enum ShellLexError: Error, Equatable, CustomStringConvertible {
    case unterminated(String)

    public var description: String {
        switch self {
        case .unterminated(let what): "unterminated \(what)"
        }
    }
}

/// A small POSIX shell tokenizer: words with quoting, expansions and substitutions, the `;` `&&` `||` `|` `&`
/// separators, redirections and here-documents. It never runs anything. Anything it doesn't model is recorded as
/// unsupported rather than guessed at.
public struct ShellLexer {
    let chars: [Character]
    var index = 0
    var pendingHeredocs: [PendingHeredoc] = []
    /// Constructs found where HQ can't follow them (a substitution inside `${…}` or `$((…))`).
    var notes: [String] = []

    /// A here-document whose body starts after the current line.
    struct PendingHeredoc {
        var delimiter: String
        var quoted: Bool
        var strip: Bool
        var command: Int
        var redirect: Int
    }

    public static func parse(_ text: String) throws -> ShellScript {
        var lexer = ShellLexer(chars: Array(text))
        var script = try lexer.script(until: nil)
        script.unsupported += lexer.notes
        return script
    }

    init(chars: [Character]) { self.chars = chars }

    var current: Character? { index < chars.count ? chars[index] : nil }
    func peek(_ offset: Int = 1) -> Character? { index + offset < chars.count ? chars[index + offset] : nil }

    static let operators: Set<Character> = [";", "&", "|", "<", ">", "(", ")", "\n"]
    /// Longest first, so `>>` wins over `>`.
    static let redirectOperators = ["&>>", "<<<", "<<-", "&>", ">>", ">|", "<<", "<>", ">&", "<&", ">", "<"]

    func matches(_ text: String) -> Bool {
        for (offset, char) in text.enumerated() where peek(offset) != char { return false }
        return true
    }

    // The lexer's one dispatch on the next character; splitting it would scatter the separator rules.
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    mutating func script(until terminator: Character?) throws -> ShellScript {
        var script = ShellScript()
        var command = SimpleCommand()
        var nextPiped = false
        func finish(_ command: inout SimpleCommand, into script: inout ShellScript) {
            if !command.isEmpty { script.commands.append(command) }
            command = SimpleCommand()
        }
        while let char = current {
            if let terminator, char == terminator {
                index += 1
                finish(&command, into: &script)
                return script
            }
            switch char {
            case " ", "\t":
                index += 1
            case "\\" where peek() == "\n":
                index += 2
            case "#":  // only reached at the start of a token, where `#` starts a comment
                while let next = current, next != "\n" { index += 1 }
            case "\n", ";":
                index += 1
                if char == ";", current == ";" { script.unsupported.append("case clause") }
                command.pipedFrom = command.pipedFrom || nextPiped
                nextPiped = false
                finish(&command, into: &script)
                if char == "\n" { try readHeredocBodies(into: &script) }
            case "&":
                if peek() == "&" {
                    index += 2
                } else if peek() == ">" {
                    try redirect(into: &command, script: &script)
                    continue
                } else {
                    index += 1
                    command.background = true
                }
                command.pipedFrom = command.pipedFrom || nextPiped
                nextPiped = false
                finish(&command, into: &script)
            case "|":
                let isOr = peek() == "|"
                index += isOr || peek() == "&" ? 2 : 1
                command.pipedFrom = command.pipedFrom || nextPiped
                finish(&command, into: &script)
                nextPiped = !isOr
            case "<", ">":
                try redirect(into: &command, script: &script)
            case "(", ")":
                index += 1
                script.unsupported.append(char == "(" ? "subshell or group" : "unmatched )")
            default:
                if command.words.isEmpty, let assignment = try assignmentWord() {
                    command.assignments.append(assignment)
                } else if let fdRedirect = fdRedirectAhead() {
                    index += fdRedirect
                    try redirect(into: &command, script: &script)
                } else {
                    command.words.append(try word())
                }
            }
        }
        if let terminator { throw ShellLexError.unterminated(terminator == ")" ? "$(" : "`") }
        command.pipedFrom = command.pipedFrom || nextPiped
        finish(&command, into: &script)
        if !pendingHeredocs.isEmpty { throw ShellLexError.unterminated("here-document") }
        return script
    }

    /// Digits followed by `<` or `>` (`2>`, `2>&1`): the number of digits to skip.
    func fdRedirectAhead() -> Int? {
        var offset = 0
        while let char = peek(offset), char.isNumber { offset += 1 }
        guard offset > 0, let next = peek(offset), next == "<" || next == ">" else { return nil }
        return offset
    }

    mutating func assignmentWord() throws -> Assignment? {
        var offset = 0
        guard let first = current, first.isLetter || first == "_" else { return nil }
        while let char = peek(offset), char.isLetter || char.isNumber || char == "_" { offset += 1 }
        guard peek(offset) == "=" else { return nil }
        let name = String(chars[index..<index + offset])
        index += offset + 1
        if let char = current, char == " " || char == "\t" || char == "\n" || Self.operators.contains(char) {
            return Assignment(name: name, value: ShellWord(parts: []))
        }
        return Assignment(name: name, value: try word())
    }

    mutating func redirect(into command: inout SimpleCommand, script: inout ShellScript) throws {
        guard let symbol = Self.redirectOperators.first(where: matches) else {
            index += 1
            script.unsupported.append("redirection")
            return
        }
        index += symbol.count
        if symbol == "<" || symbol == ">", current == "(" {
            index += 1
            script.unsupported.append("process substitution")
            _ = try self.script(until: ")")
            return
        }
        while current == " " || current == "\t" { index += 1 }
        if symbol == ">&" || symbol == "<&", let char = current, char.isNumber || char == "-" {
            while let next = current, next.isNumber || next == "-" { index += 1 }
            command.redirects.append(Redirect(symbol: symbol, target: nil))
            return
        }
        let target = try word()
        if symbol == "<<" || symbol == "<<-" {
            let quoted = target.parts.contains { if case .literal(_, true) = $0 { true } else { false } }
            pendingHeredocs.append(
                PendingHeredoc(
                    delimiter: target.plain ?? target.raw, quoted: quoted, strip: symbol == "<<-",
                    command: script.commands.count, redirect: command.redirects.count))
            command.redirects.append(Redirect(symbol: symbol, target: nil))
            return
        }
        command.redirects.append(Redirect(symbol: symbol, target: target))
    }

    /// Reads the bodies of the here-documents started on the line just ended.
    mutating func readHeredocBodies(into script: inout ShellScript) throws {
        let pending = pendingHeredocs
        pendingHeredocs = []
        for heredoc in pending {
            var lines: [String] = []
            var found = false
            while index < chars.count {
                var line = ""
                while let char = current, char != "\n" {
                    line.append(char)
                    index += 1
                }
                if current == "\n" { index += 1 }
                let compare = heredoc.strip ? String(line.drop { $0 == "\t" }) : line
                if compare == heredoc.delimiter {
                    found = true
                    break
                }
                lines.append(line)
            }
            guard found else { throw ShellLexError.unterminated("here-document") }
            let text = lines.joined(separator: "\n")
            let body: ShellWord
            if heredoc.quoted {
                body = ShellWord(parts: [.literal(text, quoted: true)])
            } else {
                var inner = ShellLexer(chars: Array(text))
                body = try inner.heredocWord()
                script.unsupported += inner.notes
            }
            if heredoc.command < script.commands.count,
                heredoc.redirect < script.commands[heredoc.command].redirects.count
            {
                script.commands[heredoc.command].redirects[heredoc.redirect].body = body
            } else {
                script.unsupported.append("here-document HQ couldn't place")
            }
        }
    }
}
