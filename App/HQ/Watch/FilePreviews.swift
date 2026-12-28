import AppKit
import HQGit
import HQRuntime
import PDFKit
import QuickLookUI
import SwiftUI

/// A file's changes, with + and − beside every line, never by colour alone.
struct DiffView: View {
    let lines: [DiffLine]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lines) { line in
                    if line.kind == .gap { Divider().padding(.vertical, 6) } else { row(line) }
                }
            }
            .padding(.vertical, 8)
        }
        .accessibilityIdentifier("diff")
    }

    private func row(_ line: DiffLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(line.number.map { "\($0)" } ?? "").foregroundStyle(Theme.textMuted)
                .frame(width: 32, alignment: .trailing)
            Text(line.kind == .added ? "+" : line.kind == .removed ? "−" : " ")
                .accessibilityLabel(line.kind == .added ? "Added" : line.kind == .removed ? "Removed" : "")
            Text(line.text.isEmpty ? " " : line.text).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(Theme.mono)
        .padding(.vertical, 1).padding(.trailing, 8)
        .background(tint(line.kind))
        .accessibilityElement(children: .combine)
    }

    private func tint(_ kind: DiffLine.Kind) -> Color {
        switch kind {
        case .added: Theme.good.opacity(0.14)
        case .removed: Theme.brick.opacity(0.14)
        default: .clear
        }
    }
}

struct FilePreview: View {
    let file: WatchView.File

    var body: some View {
        switch file.preview {
        case .text(let text):
            ScrollView {
                Text(text).font(Theme.mono).textSelection(.enabled).padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .markdown(let text):
            ScrollView { MarkdownView(text: text).padding(16).frame(maxWidth: .infinity, alignment: .leading) }
        case .table(let rows): SheetTable(rows: rows)
        case .web(let page, let root): WebPreview(page: page, root: root, saved: file.saved)
        case .image(let url): PicturePreview(url: url).id(file.saved)
        case .pdf(let url): PDFPreview(url: url, saved: file.saved)
        case .quickLook(let url): QuickLookPreview(url: url, saved: file.saved)
        }
    }
}

private struct PicturePreview: View {
    let url: URL

    var body: some View {
        if let picture = NSImage(contentsOf: url) {
            Image(nsImage: picture).resizable().scaledToFit()
                .frame(maxWidth: picture.size.width, maxHeight: picture.size.height).padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel(url.lastPathComponent)
        } else {
            Text("This picture can't be shown yet.").font(Theme.body).foregroundStyle(Theme.textMuted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct PDFPreview: NSViewRepresentable {
    let url: URL
    let saved: Date

    final class Shown { var saved: Date? }
    func makeCoordinator() -> Shown { Shown() }
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {
        guard context.coordinator.saved != saved else { return }
        context.coordinator.saved = saved
        view.document = PDFDocument(url: url)
    }
}

/// 3D models, documents and anything else the Mac can show.
private struct QuickLookPreview: NSViewRepresentable {
    let url: URL
    let saved: Date

    final class Shown { var saved: Date? }
    func makeCoordinator() -> Shown { Shown() }
    func makeNSView(context: Context) -> QLPreviewView { QLPreviewView(frame: .zero, style: .compact) }
    func updateNSView(_ view: QLPreviewView, context: Context) {
        guard context.coordinator.saved != saved else { return }
        context.coordinator.saved = saved
        view.previewItem = url as NSURL
    }
}

/// A CSV file as a table; a click on a column's name sorts by it.
struct SheetTable: View {
    struct Row: Identifiable {
        let id: Int
        let cells: [String]
        subscript(column: Int) -> String { cells.indices.contains(column) ? cells[column] : "" }
    }
    private let names: [String]
    private let rows: [Row]
    @State private var order: [KeyPathComparator<Row>] = []

    init(rows: [[String]]) {
        names = rows.first ?? []
        self.rows = rows.dropFirst().enumerated().map { Row(id: $0.offset, cells: $0.element) }
    }

    var body: some View {
        Table(order.isEmpty ? rows : rows.sorted(using: order), sortOrder: $order) {
            TableColumnForEach(Array(names.enumerated()), id: \.offset) { index, name in
                TableColumn(name, sortUsing: KeyPathComparator(\Row[index], comparator: .localizedStandard)) { row in
                    Text(row[index]).font(Theme.body).monospacedDigit()
                }
            }
        }
        .accessibilityIdentifier("sheet")
    }
}
