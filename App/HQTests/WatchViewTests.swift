import AppKit
import HQGit
import Network
import SwiftUI
import Synchronization
import Testing
import WebKit

@testable import HQ
@testable import HQRuntime

/// Watch and Replay as pictures, safe Markdown, and the web view that runs and loads nothing.
@Suite("Watch views", .serialized)
@MainActor
struct WatchViewTests {
    static let saved = Date(timeIntervalSince1970: 1_782_400_000)

    static func work(_ name: String, _ preview: WatchView.Preview, changes: [DiffLine] = []) -> WatchView {
        var view = WatchView(goalTitle: "Coffee shop website", taskTitle: "Build the menu page", isRunning: true)
        view.file = .init(name: name, saved: saved, preview: preview, changes: changes)
        view.files = [name, "src/menu.html"]
        view.terminal = [
            LogLine(id: 1, time: saved, kind: .did, text: "Ran npm test"),
            LogLine(id: 2, time: saved, kind: .trouble, text: "1 test failed: the hours aren't sorted"),
        ]
        view.sources = ["https://developer.mozilla.org/en-US/docs/Web/HTML/Element/table"]
        return view
    }

    static let changes: [DiffLine] = [
        DiffLine(id: 0, kind: .same, number: 11, text: "const days = shop.days;"),
        DiffLine(id: 1, kind: .removed, number: 12, text: "return days;"),
        DiffLine(id: 2, kind: .added, number: 12, text: "return days.sort((a, b) => a.order - b.order);"),
        DiffLine(id: 3, kind: .gap, number: nil, text: ""),
        DiffLine(id: 4, kind: .same, number: 40, text: "}"),
    ]
    static let report = """
        # Coffee shop website
        Everything is **built** and [tested](https://example.com).

        ## What changed
        1. The menu page
        2. Its opening hours
           - sorted by day

        > The colours were your choice.

        | Page | State |
        |---|---|
        | Menu | Done |
        | Hours | Done |

        ```
        npm test
        ```
        """

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let size = CGSize(width: 520, height: 420)
        func draw(_ view: WatchView, _ name: String) async throws {
            _ = try await Picture.draw(
                WatchContent(view: view, picked: .constant(nil)).background(Theme.surface), name, size, dark: dark)
        }
        try await draw(Self.work("src/hours.js", .text("x"), changes: Self.changes), "watch-code")
        try await draw(Self.work("docs/report.md", .markdown(Self.report)), "watch-document")
        try await draw(
            Self.work("prices.csv", .table([["Shop", "Price"], ["Bean there", "3.50"], ["Grounds", "12.00"]])),
            "watch-table")
        let model = AppModel()
        model.building = .opening()
        _ = try await Picture.draw(WatchWall(model: model), "watch-wall", CGSize(width: 800, height: 500), dark: dark)
    }

    // MARK: Markdown

    @Test func markdownKeepsItsShape() throws {
        let blocks = try #require(Markdown(Self.report)).blocks
        #expect(blocks.count == 9)
        guard case .heading(1, _) = blocks[0], case .item(0, "1.", _) = blocks[3], case .item(1, "•", _) = blocks[5],
            case .quote = blocks[6], case .table(let rows) = blocks[7]
        else { return #expect(Bool(false), "\(blocks)") }
        #expect(
            rows.map { $0.map { String($0.characters) } } == [
                ["Page", "State"], ["Menu", "Done"], ["Hours", "Done"],
            ])
        #expect(blocks[8] == .code("npm test"))
    }

    @Test func markdownRunsAndLoadsNothing() throws {
        let text = """
            <script>alert(1)</script>

            Hi <b onclick="x()">you</b> ![a picture](https://evil.example/track.png) [web](http://plain.example) \
            [run](javascript:alert(1)) [secret](file:///etc/passwd) [ok](https://example.com) \
            [mine](file:///Users/me/HQ/work/a.md) [out](file:///Users/me/HQ/../.ssh/id)
            """
        let markdown = try #require(Markdown(text, home: URL(filePath: "/Users/me")))
        var links: [String] = [], words = ""
        for case .paragraph(let text) in markdown.blocks {
            words += String(text.characters)
            for run in text.runs {
                #expect(run.imageURL == nil)
                if let link = run.link { links.append(link.absoluteString) }
            }
        }
        #expect(links == ["https://example.com", "file:///Users/me/HQ/work/a.md"])
        #expect(!words.contains("<") && !words.contains("alert") && words.contains("a picture"))
    }

    // MARK: The web view

    /// Counts who connects.
    final class Server: Sendable {
        let count = Mutex(0)
        let listener: NWListener
        init() throws {
            listener = try NWListener(using: .tcp, on: .any)
            listener.newConnectionHandler = { [weak self] connection in
                self?.count.withLock { $0 += 1 }
                connection.cancel()
            }
            listener.start(queue: .global())
        }
    }

    @Test func thePageRunsNoScriptAndLoadsOnlyFiles() async throws {
        let server = try Server()
        defer { server.listener.cancel() }
        for _ in 0..<100 where server.listener.port == nil || server.listener.port == .any {
            try await Task.sleep(for: .milliseconds(20))
        }
        let port = try #require(server.listener.port?.rawValue)
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-web-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = folder.appending(path: "index.html"), far = "http://127.0.0.1:\(port)"
        try """
        <html><head><title>still</title><link rel="stylesheet" href="near.css">
        <link rel="stylesheet" href="\(far)/a.css"><style>@import url("\(far)/b.css");</style></head>
        <body><img src="\(far)/c.png"><iframe src="\(far)/d.html"></iframe>
        <script>document.title = "ran"; fetch("\(far)/e")</script></body></html>
        """.write(to: page, atomically: true, encoding: .utf8)
        try "body { color: rgb(1, 2, 3) }".write(
            to: folder.appending(path: "near.css"), atomically: true, encoding: .utf8)

        let coordinator = WebPreview.Coordinator()
        coordinator.show(page, folder, Self.saved, in: NSView(frame: CGRect(x: 0, y: 0, width: 300, height: 300)))
        await coordinator.loading?.value
        let web = try #require(coordinator.web)
        for _ in 0..<200 where web.isLoading || web.title?.isEmpty != false {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(500))
        #expect(web.title == "still" && server.count.withLock { $0 } == 0)
        let colour = try await web.evaluateJavaScript("getComputedStyle(document.body).color") as? String
        #expect(colour == "rgb(1, 2, 3)", "the page's own files do load")

        // The same page in an ordinary web view does both, so the test would notice.
        let plain = WKWebView(frame: .zero)
        plain.loadFileURL(page, allowingReadAccessTo: folder)
        for _ in 0..<200 where plain.title != "ran" || server.count.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(plain.title == "ran" && server.count.withLock { $0 } > 0)
    }

    @Test func theWallFillsItsPlacesWithWhoeverWorks() {
        #expect(WatchWall.fill([nil, "b", nil, nil], working: ["a", "b", "c"]) == ["a", "b", "c", nil])
        #expect(WatchWall.fill([nil, nil, nil, nil], working: ["a", "b", "c", "d", "e"]) == ["a", "b", "c", "d"])
    }
}
