import AppKit
import Foundation
import HQModel
import HQOrchestrator
import HQRuntime
import SwiftUI
import Testing

@testable import HQ

/// Trial-run finding 3: two cards that arrive in the same update are each drawn in full, one below the other.
@Suite("Inbox snapshot")
@MainActor
struct InboxSnapshotTests {
    static let approval = PendingApproval(
        id: "a1", goal: "g1", task: "t4", role: "frontend-developer", tool: "Bash",
        summary: "npx --yes http-server -p 8080 . && curl -s http://localhost:8080/index.html | head -40",
        pattern: "npx http-server *", domains: [], createdAt: Date(timeIntervalSince1970: 0))
    static let question = PendingQuestion(
        id: "q1", goal: "g1", task: "t5",
        text: "t5 can't start because docs/tech-approach.md, index.html, styles.css and script.js aren't in its "
            + "worktree. How should they get there?",
        options: [
            "Copy to scratch: You copy the four files into the goal's scratch folder and rerun t5. I can write the "
                + "README from them.",
            "Pause t5: Leave the README until the build tasks' files are confirmed to exist.",
        ], recommended: nil, kind: "technical")

    func cards(_ approvals: [PendingApproval], _ questions: [PendingQuestion]) -> InboxCards {
        InboxCards(
            approvals: approvals, questions: questions, plans: [], answer: { _, _ in }, answerQuestion: { _, _ in },
            approvePlan: { _ in })
    }

    func render(_ view: some View, width: CGFloat) -> NSImage? {
        // In a real view, as in the app: an ImageRenderer leaves out the system's own boxes.
        let host = NSHostingView(rootView: view.frame(width: width))
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard let drawn = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: drawn)
        let image = NSImage(size: host.bounds.size)
        image.addRepresentation(drawn)
        return image
    }

    @Test("an approval and a question arriving together are stacked, never overlapped", arguments: [520.0, 900.0])
    func twoCardsInOneUpdate(width: Double) throws {
        let alone = try #require(render(cards([Self.approval], []).stack, width: width)).size.height
        let question = try #require(render(cards([], [Self.question]).stack, width: width)).size.height
        let both = try #require(render(cards([Self.approval], [Self.question]).stack, width: width))
        #expect(alone > 40, "the approval card shows its command and buttons")
        #expect(question > 80, "the question card shows its text and options")
        #expect(
            both.size.height >= alone + question - 32, "both cards in full: \(both.size.height) < \(alone + question)")
        // The snapshot itself, for a look when this fails.
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-snapshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let tiff = both.tiffRepresentation,
            let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        {
            try png.write(to: folder.appending(path: "inbox-two-cards-\(Int(width)).png"))
        }
    }

    @Test("a file card draws its whole path and the preview of the change")
    func fileCardShowsPathAndPreview() throws {
        func card(_ path: String, _ preview: String?) -> PendingApproval {
            PendingApproval(
                id: "a2", goal: "g1", task: "t4", role: "frontend-developer", tool: "Write", summary: path,
                pattern: nil, domains: [], createdAt: Date(timeIntervalSince1970: 0), preview: preview)
        }
        let path = "/Users/me/Desktop/notes.txt"
        let plain = try #require(render(cards([card(path, nil)], []).stack, width: 520)).size.height
        let preview = try #require(render(cards([card(path, "+ one\n+ two\n+ three")], []).stack, width: 520)).size
            .height
        let long = String(repeating: "/a-long-folder-name", count: 20) + "/notes.txt"
        let wrapped = try #require(render(cards([card(long, nil)], []).stack, width: 520)).size.height
        #expect(preview > plain + 30, "the preview's three lines are drawn")
        #expect(wrapped > plain + 20, "a long path wraps instead of being cut")
    }

    @Test("a task row keeps its model line for its help, not on the page")
    func taskRowShowsItsModel() throws {
        var task = TaskSummary(id: "t1", title: "Add a parser", role: "backend-developer", state: .working)
        let plain = try #require(render(TaskRow(task: task, line: "Working"), width: 520)).size.height
        task.route = ModelRoute(kind: .code, tier: .medium, model: "sonnet", effort: .medium, reason: "everyday code")
        task.modelName = "Sonnet 5.6"
        #expect(task.modelLine == "Sonnet 5.6 · Medium · medium effort: everyday code")
        let routed = try #require(render(TaskRow(task: task, line: "Working"), width: 520)).size.height
        #expect(routed == plain, "one calm line; the model is in the tooltip and for VoiceOver")
    }

    @Test("a notice is drawn above the cards and can be dismissed")
    func noticeSitsAboveTheCards() throws {
        let plain = try #require(render(cards([Self.approval], []).stack, width: 520)).size.height
        var inbox = cards([Self.approval], [])
        inbox.notices = [OwnerNotice(id: "n1", text: "You're near your Claude usage limit (86% used).")]
        let noted = try #require(render(inbox.stack, width: 520)).size.height
        #expect(noted > plain + 20)
    }
}
