import HQBuilding
import HQRuntime
import SwiftUI

/// The Meetings page. Read only while it is on screen.
@MainActor @Observable
final class MeetingsModel {
    var entries: [MeetingEntry] = []
    var parts: [MeetingPart] = []
    var isRead = false
    /// "goal/task", or a meeting's number; nil shows the newest.
    var selected: String?

    var shown: MeetingEntry? {
        entries.first { "\($0.id)" == selected } ?? entries.first { $0.place == selected } ?? entries.first
    }

    func pull(_ office: Office) async {
        entries = (try? await office.meetings()) ?? entries
        isRead = true
        read(office)
    }

    func read(_ office: Office) {
        let now = shown.map(office.transcript) ?? []
        if now != parts { parts = now }
    }
}

struct MeetingsView: View {
    let model: AppModel
    private var meetings: MeetingsModel { model.meetings }

    var body: some View {
        Group {
            if let shown = meetings.shown {
                HSplitView {
                    List(meetings.entries, selection: selection) { MeetingRow(meeting: $0).tag("\($0.id)") }
                        .frame(minWidth: 220, idealWidth: 280)
                    MeetingDetail(meeting: shown, parts: meetings.parts, names: name, send: send) {
                        model.inboxShowsCEO = false
                        model.section = .inbox
                    }
                    .id(shown.id)
                    .frame(minWidth: 380, maxWidth: .infinity)
                }
            } else {
                ContentUnavailableView(
                    meetings.isRead
                        ? "No meetings yet. The team meets when a choice has more than one good answer." : "Reading…",
                    systemImage: "person.2"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityIdentifier("meetings")
        .task {
            guard let office = model.office else { return }
            await meetings.pull(office)
        }
    }

    private var selection: Binding<String?> {
        Binding {
            meetings.shown.map { "\($0.id)" }
        } set: {
            meetings.selected = $0
            if let office = model.office { meetings.read(office) }
        }
    }

    private func name(_ role: String) -> String {
        let key = Roster.key(role)
        return model.names[key] ?? Roster[key]?.label ?? role
    }

    private func send(_ text: String) {
        guard let meeting = meetings.shown else { return }
        model.act("That didn't reach the meeting") { try await $0.addToMeeting(meeting, text) }
    }
}

private struct MeetingRow: View {
    let meeting: MeetingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meeting.question).font(Theme.headline).lineLimit(2)
            Text("\(MeetingDetail.state(meeting.ending)) · \(meeting.goalTitle)")
                .font(Theme.label).foregroundStyle(Theme.textMuted).lineLimit(1)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// The agenda, everyone's position, the discussion and what came of it, as rows.
struct MeetingDetail: View {
    let meeting: MeetingEntry
    let parts: [MeetingPart]
    let names: (String) -> String
    let send: (String) -> Void
    let openInbox: () -> Void
    @State private var note = ""
    @State private var sent: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    outcome
                    ForEach(parts) { part in
                        if let title = title(before: part) {
                            Text(title).font(Theme.section).accessibilityAddTraits(.isHeader)
                        }
                        row(part)
                    }
                    if parts.isEmpty {
                        Text("The notes of this meeting are gone.").font(Theme.body).foregroundStyle(Theme.textMuted)
                    }
                    ForEach(waiting, id: \.self) { text in
                        said("You, for the next round", text).foregroundStyle(Theme.textMuted)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .defaultScrollAnchor(meeting.ending == .live ? .bottom : .top)
            if meeting.ending == .live { box }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(meeting.question).font(Theme.title).fixedSize(horizontal: false, vertical: true)
            Text("\(meeting.goalTitle) · \(meeting.taskTitle)").font(Theme.body)
            let day = meeting.started.formatted(.dateTime.day().month(.abbreviated).hour().minute())
            Text("\(day) · CEO, \(meeting.attendees.map(names).formatted(.list(type: .and, width: .narrow)))")
                .font(Theme.label).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private var outcome: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Self.state(meeting.ending)).font(Theme.headline)
            switch meeting.ending {
            case .owner(let choice): Text(choice)
            case .ceo(let choice, let why):
                Text(choice)
                if !why.isEmpty { Text(why).foregroundStyle(Theme.textMuted) }
            case .waiting: Button("Open the card") { openInbox() }.controlSize(.small)
            case .live, .cut: EmptyView()
            }
        }
        .font(Theme.body).textSelection(.enabled)
        .padding(12)
        .frame(maxWidth: MarkdownView.width, alignment: .leading)
        .background(Theme.surfaceRaised, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("meeting-outcome")
    }

    static func state(_ ending: MeetingEntry.Ending) -> String {
        switch ending {
        case .live: "Going on now"
        case .waiting: "Waiting for your decision"
        case .owner: "You decided"
        case .ceo: "The CEO decided"
        case .cut: "Ended without a decision"
        }
    }

    private func title(before part: MeetingPart) -> String? {
        guard part.id == 0 || parts[part.id - 1].kind != part.kind else { return nil }
        switch part.kind {
        case .brief: return "Agenda"
        case .position: return "Positions"
        case .round(let number): return "Round \(number)"
        }
    }

    @ViewBuilder private func row(_ part: MeetingPart) -> some View {
        if part.kind == .brief {
            MarkdownView(text: part.text.replacingOccurrences(of: "\n", with: "\n\n"))
        } else {
            said(part.role.map(names) ?? "You", part.text, face: part.role)
        }
    }

    private func said(_ who: String, _ text: String, face: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let face { Face(who: face) }
                Text(who).font(Theme.headline)
            }
            MarkdownView(text: text)
        }
        .accessibilityElement(children: .contain)
    }

    /// What the owner sent that no round has taken up yet.
    private var waiting: [String] {
        let heard = parts.filter { $0.role == nil }.map(\.text).joined(separator: "\n")
        return sent.filter { !heard.contains($0) }
    }

    private var box: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                TextField("Add a fact or ask the room…", text: $note).textFieldStyle(.roundedBorder)
                    .onSubmit(add).accessibilityIdentifier("meeting-note")
                Button("Add", action: add).disabled(note.trimmed.isEmpty)
                    .help("They answer it in the next round.")
            }
            .padding(12)
        }
    }

    private func add() {
        guard !note.trimmed.isEmpty else { return }
        send(note.trimmed)
        sent.append(note.trimmed)
        note = ""
    }
}
