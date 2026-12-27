import Foundation

/// Words: quoting, escapes and the expansions inside them.
extension ShellLexer {
    /// An unquoted here-document body: like double-quoted text, without the closing quote.
    mutating func heredocWord() throws -> ShellWord {
        var parts: [WordPart] = []
        var text = ""
        while let char = current {
            if char == "$" || char == "`" {
                if !text.isEmpty { parts.append(.literal(text, quoted: true)) }
                text = ""
                parts.append(try expansion())
            } else if char == "\\", let next = peek(), "$`\\".contains(next) {
                text.append(next)
                index += 2
            } else {
                text.append(char)
                index += 1
            }
        }
        if !text.isEmpty { parts.append(.literal(text, quoted: true)) }
        return ShellWord(parts: parts)
    }

    mutating func word() throws -> ShellWord {
        var parts: [WordPart] = []
        var text = ""
        func flush(quoted: Bool = false) {
            if !text.isEmpty { parts.append(.literal(text, quoted: quoted)) }
            text = ""
        }
        while let char = current {
            if char == " " || char == "\t" || Self.operators.contains(char) { break }
            switch char {
            case "'":
                flush()
                parts.append(try singleQuoted())
            case "\"":
                flush()
                index += 1
                parts += try doubleQuoted()
            case "\\":
                index += 1
                if let next = current {
                    if next != "\n" {
                        flush()
                        parts.append(.literal(String(next), quoted: true))
                    }
                    index += 1
                }
            case "$", "`":
                flush()
                parts.append(try expansion())
            default:
                text.append(char)
                index += 1
            }
        }
        flush()
        return ShellWord(parts: parts)
    }

    mutating func singleQuoted() throws -> WordPart {
        index += 1
        var quoted = ""
        while let next = current, next != "'" {
            quoted.append(next)
            index += 1
        }
        guard current == "'" else { throw ShellLexError.unterminated("'") }
        index += 1
        return .literal(quoted, quoted: true)
    }

    mutating func doubleQuoted() throws -> [WordPart] {
        var parts: [WordPart] = []
        var text = ""
        while let char = current, char != "\"" {
            switch char {
            case "\\":
                if let next = peek(), "$`\"\\\n".contains(next) {
                    if next != "\n" { text.append(next) }
                    index += 2
                } else {
                    text.append(char)
                    index += 1
                }
            case "$", "`":
                if !text.isEmpty { parts.append(.literal(text, quoted: true)) }
                text = ""
                parts.append(try expansion())
            default:
                text.append(char)
                index += 1
            }
        }
        guard current == "\"" else { throw ShellLexError.unterminated("\"") }
        index += 1
        if !text.isEmpty || parts.isEmpty { parts.append(.literal(text, quoted: true)) }
        return parts
    }

    /// At `$` or a backtick.
    mutating func expansion() throws -> WordPart {
        if current == "`" { return try backtick() }
        index += 1  // $
        guard let char = current else { return .literal("$", quoted: false) }
        if char == "(" {
            if peek() == "(" { return try arithmetic() }
            index += 1
            return .substitution(try script(until: ")"))
        }
        if char == "{" { return try braced() }
        if char.isLetter || char == "_" {
            var name = ""
            while let next = current, next.isLetter || next.isNumber || next == "_" {
                name.append(next)
                index += 1
            }
            return .variable(name)
        }
        if char.isNumber || "?$!#@*-".contains(char) {
            index += 1
            return .dynamic("$\(char)")
        }
        return .literal("$", quoted: false)
    }

    mutating func backtick() throws -> WordPart {
        index += 1
        var raw = ""
        while let char = current, char != "`" {
            if char == "\\", let next = peek(), "`$\\".contains(next) {
                raw.append(next)
                index += 2
                continue
            }
            raw.append(char)
            index += 1
        }
        guard current == "`" else { throw ShellLexError.unterminated("`") }
        index += 1
        return .substitution(try ShellLexer.parse(raw))
    }

    /// `$((…))`: dynamic. A command substitution inside it can't be followed, so it is noted as unsupported.
    mutating func arithmetic() throws -> WordPart {
        let start = index - 1
        var depth = 0
        while let next = current {
            if next == "(" { depth += 1 }
            if next == ")" { depth -= 1 }
            index += 1
            if depth == 0 { break }
        }
        guard depth == 0 else { throw ShellLexError.unterminated("$((") }
        let text = String(chars[start..<index])
        if text.dropFirst(3).contains("$(") || text.contains("`") { notes.append("substitution inside $((…))") }
        return .dynamic(text)
    }

    /// `${NAME}` is a variable; any other `${…}` is dynamic, and one holding a substitution is unsupported.
    mutating func braced() throws -> WordPart {
        let start = index - 1
        index += 1
        var inner = ""
        while let next = current, next != "}" {
            inner.append(next)
            index += 1
        }
        guard current == "}" else { throw ShellLexError.unterminated("${") }
        index += 1
        let isName =
            inner.first.map { $0.isLetter || $0 == "_" } == true
            && inner.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
        if inner.contains("$(") || inner.contains("`") || inner.contains("${") {
            notes.append("substitution inside ${…}")
        }
        return isName ? .variable(inner) : .dynamic(String(chars[start..<index]))
    }
}
