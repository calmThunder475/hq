import Foundation
import SwiftUI

/// Markdown as blocks the app draws itself: no HTML, no scripts, no pictures from anywhere, and links only to `https`
/// pages and to files in HQ's own folder.
struct Markdown: Equatable {
    enum Block: Equatable {
        case heading(Int, AttributedString)
        case paragraph(AttributedString)
        /// Its depth, from 0, and "•" or "3.".
        case item(Int, String, AttributedString)
        case quote(AttributedString)
        case code(String)
        case table([[AttributedString]])
        case rule
    }
    var blocks: [Block] = []

    /// Nil when it can't be read as Markdown; the caller shows the plain text then.
    init?(_ text: String, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        guard let parsed = try? AttributedString(markdown: text, options: options) else { return nil }
        let folder = home.appending(path: "HQ").path + "/"
        var last: PresentationIntent?, piece = AttributedString(), items: Set<Int> = []
        func finish() {
            if let last { add(last, piece, &items) }
            piece = AttributedString()
        }
        for run in parsed.runs {
            let inline = run.inlinePresentationIntent ?? []
            if inline.contains(.inlineHTML) || inline.contains(.blockHTML) { continue }
            if run.presentationIntent != last { finish() }
            last = run.presentationIntent
            var part = AttributedString(parsed[run.range])
            part.imageURL = nil
            part.presentationIntent = nil
            if let link = run.link, !Self.allows(link, folder) { part.link = nil }
            piece += part
        }
        finish()
    }

    static func allows(_ link: URL, _ folder: String) -> Bool {
        link.scheme == "https" || (link.isFileURL && link.standardizedFileURL.path.hasPrefix(folder))
    }

    private mutating func add(_ intent: PresentationIntent, _ text: AttributedString, _ items: inout Set<Int>) {
        guard let inner = intent.components.first else { return }
        switch inner.kind {
        case .header(let level): blocks.append(.heading(level, text))
        case .codeBlock: blocks.append(.code(String(text.characters).trimmingCharacters(in: .newlines)))
        case .thematicBreak: blocks.append(.rule)
        case .tableCell(let column): cell(column, intent, text)
        default: paragraph(intent, text, &items)
        }
    }

    private mutating func paragraph(_ intent: PresentationIntent, _ text: AttributedString, _ items: inout Set<Int>) {
        let depth = intent.components.filter {
            $0.kind == .orderedList || $0.kind == .unorderedList
        }.count
        for component in intent.components {
            if case .listItem(let ordinal) = component.kind {
                let list = intent.components.first { $0.kind == .orderedList || $0.kind == .unorderedList }
                // A second paragraph of the same item has no mark of its own.
                let isNew = items.insert(component.identity).inserted
                let mark = !isNew ? "" : list?.kind == .orderedList ? "\(ordinal)." : "•"
                return blocks.append(.item(depth - 1, mark, text))
            }
        }
        let isQuote = intent.components.contains { $0.kind == .blockQuote }
        blocks.append(isQuote ? .quote(text) : .paragraph(text))
    }

    private mutating func cell(_ column: Int, _ intent: PresentationIntent, _ text: AttributedString) {
        let isHeader = intent.components.contains { $0.kind == .tableHeaderRow }
        var rows: [[AttributedString]] = []
        if case .table(let known)? = blocks.last, !(isHeader && column == 0) {
            rows = known
            blocks.removeLast()
        }
        let row = intent.components.lazy.compactMap { component -> Int? in
            if case .tableRow(let index) = component.kind { index } else { nil }
        }.first
        let index = isHeader ? 0 : row ?? max(rows.count - 1, 0)
        while rows.count <= index { rows.append([]) }
        // Empty cells have no text of their own.
        while rows[index].count < column { rows[index].append(AttributedString()) }
        rows[index].append(text)
        blocks.append(.table(rows))
    }
}

/// Draws Markdown at a reading width, in the app's own type scale.
struct MarkdownView: View {
    /// 72 characters of body text.
    static let width: CGFloat = 560
    let text: String

    var body: some View {
        if let markdown = Markdown(text) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(markdown.blocks.enumerated()), id: \.offset) { block($0.element) }
            }
            .textSelection(.enabled)
            .frame(maxWidth: Self.width, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("This couldn't be read as Markdown, so here is the plain text.")
                    .font(Theme.label).foregroundStyle(Theme.textMuted)
                Text(text).font(Theme.body).textSelection(.enabled)
            }
            .frame(maxWidth: Self.width, alignment: .leading)
        }
    }

    @ViewBuilder private func block(_ block: Markdown.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text).font(level == 1 ? Theme.title : level == 2 ? Theme.section : Theme.headline)
                .padding(.top, level == 1 ? 0 : 8).accessibilityAddTraits(.isHeader)
        case .paragraph(let text): Text(text).font(Theme.body)
        case .item(let depth, let mark, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(mark).font(Theme.body).monospacedDigit().foregroundStyle(Theme.textMuted)
                    .frame(minWidth: 16, alignment: .trailing)
                Text(text).font(Theme.body)
            }
            .padding(.leading, CGFloat(depth) * 20)
        case .quote(let text):
            Text(text).font(Theme.body).foregroundStyle(Theme.textMuted).padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.separator).frame(width: 2) }
        case .code(let text):
            Text(text).font(Theme.mono).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceRaised, in: .rect(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.separator))
        case .table(let rows): table(rows)
        case .rule: Divider()
        }
    }

    private func table(_ rows: [[AttributedString]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { Text($0.element) }
                }
                .font(index == 0 ? Theme.headline : Theme.body)
                if index == 0 { Divider() }
            }
        }
    }
}
