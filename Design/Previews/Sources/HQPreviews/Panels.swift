// Panel previews: main window, inspector, task board, Inbox, Report and Staff window.
// Layout and copy follow docs/plan.md "UI specification" and DESIGN.md. These are drawn from plain
// SwiftUI stacks so they render anywhere; the app (M5/M6) uses NavigationSplitView, List and the
// real controls with the same tokens, rows and copy.
import SwiftUI

// MARK: Shared pieces

struct SectionHeader: View {
    @Environment(\.theme) private var t
    let title: String
    var count: Int? = nil
    var body: some View {
        HStack {
            Text(title).font(HQFont.section).foregroundStyle(t.text)
            if let count { Text("\(count)").font(HQFont.mono).foregroundStyle(t.muted) }
            Spacer()
        }
    }
}

struct Badge: View {
    @Environment(\.theme) private var t
    let text: String
    var tint: Color? = nil
    var body: some View {
        Text(text).font(HQFont.label)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background((tint ?? t.muted).opacity(0.16), in: Capsule())
            .foregroundStyle(tint ?? t.muted)
    }
}

/// An employee's face at 2× for rows (the top of their idle sprite).
struct Avatar: View {
    let who: String
    var scale = 2
    var body: some View {
        let full = Sprites.character(Employee.named(who).look, pose: .idle, height: 24)
        var face = Sprite(width: 16, height: 12)
        for y in 0..<12 { for x in 0..<16 { face[x, y] = full[x, y] } }
        return PixelCanvas(sprite: face, scale: scale)
    }
}

// MARK: Sidebar

struct SidebarView: View {
    @Environment(\.theme) private var t
    var selected = "Office"
    let items: [(String, String, String?)] = [
        ("Office", "building.2", nil), ("Task board", "rectangle.split.3x1", "7"),
        ("Inbox", "tray", "1"), ("Reports", "doc.text", "3"), ("Usage", "gauge.with.dots.needle.33percent", nil),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: Space.sm) {
                    Image(systemName: item.1).frame(width: 18).foregroundStyle(item.0 == selected ? t.primary : t.muted)
                    Text(item.0).font(HQFont.body).foregroundStyle(t.text)
                    Spacer()
                    if let c = item.2 {
                        if item.0 == "Inbox" {
                            Text(c).font(HQFont.label).padding(.horizontal, 6).padding(.vertical, 1)
                                .background(t.accent, in: Capsule()).foregroundStyle(Color.white)
                        } else {
                            Text(c).font(HQFont.mono).foregroundStyle(t.muted)
                        }
                    }
                }
                .padding(.horizontal, Space.sm).padding(.vertical, 5)
                .background(item.0 == selected ? t.selectedRow : .clear, in: RoundedRectangle(cornerRadius: Radius.md))
            }
            Text("GOALS").font(HQFont.label).foregroundStyle(t.muted).padding(.top, Space.lg).padding(.leading, Space.sm)
            HStack(spacing: Space.sm) {
                Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(t.primary).frame(width: 18)
                Text("Coffee site").font(HQFont.body).foregroundStyle(t.text)
                Spacer()
                Text("Building").font(HQFont.label).foregroundStyle(t.muted)
            }.padding(.horizontal, Space.sm).padding(.vertical, 5)
            HStack(spacing: Space.sm) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(t.primary).frame(width: 18)
                Text("PM apps comparison").font(HQFont.body).foregroundStyle(t.text)
                Spacer()
            }.padding(.horizontal, Space.sm).padding(.vertical, 5)
            Spacer()
        }
        .padding(Space.sm)
        .frame(width: 220)
        .background(t.surface)
    }
}

// MARK: Inspector

struct InspectorView: View {
    @Environment(\.theme) private var t
    var who = "Dev 2"
    var state: WorkState = .waiting

    let log = [
        "10:41:02  Read  package.json",
        "10:41:05  Edit  src/components/Menu.tsx  +38 −4",
        "10:41:19  Bash  npm run lint  ✓",
        "10:41:31  Bash  npm install zod   (waiting for you)",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.md) {
                Avatar(who: who, scale: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(who).font(HQFont.title).foregroundStyle(t.text)
                    Text("Developer · Claude Code · Sonnet").font(HQFont.label).foregroundStyle(t.muted)
                }
            }
            StateLabel(state: state)

            // The one thing that needs the owner, at the top.
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Wants to run a command").font(HQFont.headline).foregroundStyle(t.text)
                Text("npm install zod").font(HQFont.mono).foregroundStyle(t.text)
                    .padding(Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                    .background(t.raised, in: RoundedRectangle(cornerRadius: Radius.sm))
                Text("Installs a package into the coffee-site worktree. Asked 2 min ago.")
                    .font(HQFont.label).foregroundStyle(t.muted)
                HStack(spacing: Space.sm) {
                    Button("Allow once") {}.buttonStyle(PrimaryButton())
                    Button("Deny") {}.buttonStyle(SecondaryButton(destructive: true))
                }
                Text("Always allow for Dev 2").font(HQFont.label).foregroundStyle(t.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.md)
            .background(t.needsYouRow, in: RoundedRectangle(cornerRadius: Radius.md))

            labeled("Current task") {
                Text("Build the menu section with prices from menu.json").font(HQFont.body).foregroundStyle(t.text)
                Text("Coffee site · step 4 of 9 · started 10:32").font(HQFont.label).foregroundStyle(t.muted)
            }
            labeled("Live log") {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(log, id: \.self) { Text($0).font(HQFont.mono).foregroundStyle(t.text).lineLimit(1) }
                }
                .padding(Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(t.raised, in: RoundedRectangle(cornerRadius: Radius.sm))
            }
            labeled("Files changed · 3") {
                ForEach(["src/components/Menu.tsx", "src/data/menu.json", "src/styles/menu.css"], id: \.self) {
                    Text($0).font(HQFont.mono).foregroundStyle(t.text)
                }
            }
            Spacer()
            Hairline()
            HStack {
                Text("Message Dev 2…").font(HQFont.body).foregroundStyle(t.muted)
                    .padding(.horizontal, Space.sm).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: Radius.md).stroke(t.separator))
                Button("Pause") {}.buttonStyle(SecondaryButton())
                Button("Stop") {}.buttonStyle(SecondaryButton(destructive: true))
            }
        }
        .padding(Space.lg)
        .frame(width: 320)
        .background(t.surface)
    }

    @ViewBuilder func labeled<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(HQFont.label).foregroundStyle(t.muted)
            c()
        }
    }
}

// MARK: Main window

struct MainWindowView: View {
    @Environment(\.theme) private var t
    var body: some View {
        VStack(spacing: 0) {
            // Toolbar: title names section and goal (trunk test); New goal and Pause everyone always present.
            HStack(spacing: Space.md) {
                HStack(spacing: 6) { ForEach([Color(hex: 0xEE6A5F), Color(hex: 0xF5BF4F), Color(hex: 0x61C454)], id: \.self) { Circle().fill($0).frame(width: 12, height: 12) } }
                Text("Office · Coffee site").font(HQFont.headline).foregroundStyle(t.text).padding(.leading, 140)
                Spacer()
                Text("3 working · 1 waiting for you").font(HQFont.label).foregroundStyle(t.muted)
                Button { } label: { Label("Pause everyone", systemImage: "pause.fill") }.buttonStyle(SecondaryButton())
                Button { } label: { Label("New goal", systemImage: "plus") }.buttonStyle(PrimaryButton())
            }
            .padding(.horizontal, Space.lg).frame(height: 52)
            .background(t.surface)
            Hairline()
            HStack(spacing: 0) {
                SidebarView()
                Rectangle().fill(t.separator).frame(width: 1)
                let (sprite, signals, _) = OfficeBuilder.scene(ArtDirection.a)
                ZStack {
                    Px.night.color // letterbox
                    ZStack {
                        PixelCanvas(sprite: sprite, scale: 2)
                        PixelCanvas(sprite: signals, scale: 2)
                    }
                }
                .frame(width: 800, height: 760).clipped()
                Rectangle().fill(t.separator).frame(width: 1)
                InspectorView()
            }
        }
        .frame(width: 1342, height: 813)
        .background(t.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.lg))
    }
}

// MARK: Task board

/// Puts a 1px separator between rows (DESIGN.md: five columns of rows, not cards).
struct RowsWithHairlines: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(children) { child in
                child
                if child.id != children.last?.id { Hairline() }
            }
        }
    }
}

struct TaskRow: View {
    @Environment(\.theme) private var t
    let title: String, who: String
    var state: WorkState = .working
    var note: String? = nil
    var approve = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(HQFont.body).foregroundStyle(t.text).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                Avatar(who: who, scale: 1)
                Text(who).font(HQFont.label).foregroundStyle(t.muted)
                Spacer()
                StateLabel(state: state)
            }
            if let note { Text(note).font(HQFont.label).foregroundStyle(state.color(t)) }
            if approve { Button("Approve plan") {}.buttonStyle(PrimaryButton()).padding(.top, 2) }
        }
        .padding(.vertical, Space.sm).padding(.horizontal, state == .waiting ? Space.sm : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        // A row, not a card: only the one that needs you gets the lamp tint.
        .background(state == .waiting ? t.needsYouRow : .clear, in: RoundedRectangle(cornerRadius: Radius.sm))
    }
}

struct TaskBoardView: View {
    @Environment(\.theme) private var t
    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("Task board").font(HQFont.title).foregroundStyle(t.text)
                Text("Coffee site").font(HQFont.body).foregroundStyle(t.muted)
                Spacer()
                Text("Plan approved 10:30 · 9 tasks").font(HQFont.label).foregroundStyle(t.muted)
            }
            HStack(alignment: .top, spacing: Space.md) {
                column("Planned", 2) {
                    TaskRow(title: "Contact form posts to a mailto: draft", who: "Dev", state: .paused, note: "Waits for the menu section")
                    TaskRow(title: "Write the Report", who: "CEO", state: .paused)
                }
                column("Working", 3) {
                    TaskRow(title: "Build the menu section from menu.json", who: "Dev 2", state: .waiting, note: "Waiting for you: npm install zod")
                    TaskRow(title: "Hero and opening hours", who: "Dev", state: .working)
                    TaskRow(title: "Menu copy, 12 items", who: "Writer", state: .paused, note: "Paused by you")
                }
                column("In review", 1) {
                    TaskRow(title: "Page layout and type scale", who: "Designer", state: .review, note: "QA is checking")
                }
                column("Blocked", 1) {
                    TaskRow(title: "Lighthouse check", who: "QA", state: .stuck, note: "Hooks didn't load. Open QA for the fix.")
                }
                column("Done", 2) {
                    TaskRow(title: "Spec: one page, menu, contact form", who: "Product", state: .done)
                    TaskRow(title: "Architecture and test plan", who: "Tech lead", state: .done)
                }
            }
        }
        .padding(Space.xl)
        .frame(width: 1100)
        .background(t.surface)
    }

    @ViewBuilder func column<C: View>(_ title: String, _ n: Int, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.xs) {
                Text(title).font(HQFont.label).foregroundStyle(t.muted)
                Text("\(n)").font(HQFont.mono).foregroundStyle(t.muted)
            }.padding(.bottom, Space.xs)
            Hairline()
            _VariadicView.Tree(RowsWithHairlines()) { c() }
            Spacer(minLength: 0)
        }
        .frame(width: 200)
    }
}

// MARK: Inbox

struct InboxView: View {
    @Environment(\.theme) private var t
    var empty = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Inbox").font(HQFont.title).foregroundStyle(t.text)
            if empty {
                VStack(spacing: Space.sm) {
                    Image(systemName: "tray").font(.system(size: 28)).foregroundStyle(t.muted)
                    Text("No approvals waiting. Your team is working.").font(HQFont.body).foregroundStyle(t.muted)
                }.frame(maxWidth: .infinity, minHeight: 200)
            } else {
                approval
                Hairline()
                question
                Hairline()
                expired
            }
            Spacer(minLength: 0)
        }
        .padding(Space.xl)
        .frame(width: 640)
        .background(t.surface)
    }

    var approval: some View {
        HStack(alignment: .top, spacing: Space.md) {
            Avatar(who: "Dev 2", scale: 2)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack { Text("Dev 2 wants to run a command").font(HQFont.headline).foregroundStyle(t.text); Spacer(); Text("2 min ago").font(HQFont.label).foregroundStyle(t.muted) }
                Text("npm install zod").font(HQFont.mono).foregroundStyle(t.text)
                Text("Coffee site · in Dev 2's worktree · adds 1 package").font(HQFont.label).foregroundStyle(t.muted)
                HStack(spacing: Space.sm) {
                    Button("Allow once") {}.buttonStyle(PrimaryButton())
                    Button("Always for Dev 2") {}.buttonStyle(SecondaryButton())
                    Button("Deny") {}.buttonStyle(SecondaryButton(destructive: true))
                }.padding(.top, Space.xs)
            }
        }
        .padding(Space.md)
        .background(t.needsYouRow, in: RoundedRectangle(cornerRadius: Radius.md))
    }

    var question: some View {
        HStack(alignment: .top, spacing: Space.md) {
            Avatar(who: "Designer", scale: 2)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack { Text("Designer asks").font(HQFont.headline).foregroundStyle(t.text); Spacer(); Text("8 min ago").font(HQFont.label).foregroundStyle(t.muted) }
                Text("Should prices show the currency symbol on every item, or once in the heading?")
                    .font(HQFont.body).foregroundStyle(t.text)
                HStack(spacing: Space.sm) {
                    Button("Every item") {}.buttonStyle(SecondaryButton())
                    Button("Once in the heading") {}.buttonStyle(SecondaryButton())
                    Text("or reply in your own words").font(HQFont.label).foregroundStyle(t.muted)
                }.padding(.top, Space.xs)
            }
        }
        .padding(.horizontal, Space.md)
    }

    var expired: some View {
        HStack(spacing: Space.md) {
            Avatar(who: "Researcher", scale: 2).opacity(0.5)
            Text("Researcher wanted to open example.com").font(HQFont.body).foregroundStyle(t.muted)
            Spacer()
            Text("Expired; Researcher moved on.").font(HQFont.label).foregroundStyle(t.muted)
        }
        .padding(.horizontal, Space.md)
    }
}

// MARK: Report

struct ReportView: View {
    @Environment(\.theme) private var t
    let phases: [(String, Bool)] = [("Plan approved", true), ("Built in 4 worktrees", true), ("Lint and tests pass", true),
                                    ("QA passed on the second try", true), ("/review clean", true), ("Ready to merge", true)]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Coffee site is ready").font(HQFont.title).foregroundStyle(t.text)
                Text("Finished 11:52 · 1 h 20 min · 6 employees · branch hq/coffee-site").font(HQFont.label).foregroundStyle(t.muted)
            }
            HStack(spacing: Space.sm) {
                Button { } label: { Label("Merge into main", systemImage: "arrow.triangle.merge") }.buttonStyle(PrimaryButton())
                Button("Open in Xcode") {}.buttonStyle(SecondaryButton())
                Button("Show in Finder") {}.buttonStyle(SecondaryButton())
                Spacer()
                Button("Discard to Trash") {}.buttonStyle(SecondaryButton(destructive: true))
            }
            Text("Merge preflight: your main branch is clean, and the goal branch merges without conflicts.")
                .font(HQFont.label).foregroundStyle(t.muted)
            Hairline()
            HStack(alignment: .top, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("What was done").font(HQFont.section).foregroundStyle(t.text)
                    Text("A one-page site with the menu from menu.json (12 items, prices in one place), opening hours, and a contact form that opens a mail draft. Nothing is sent; the form only fills in your mail app.")
                        .font(HQFont.body).foregroundStyle(t.text).frame(width: 460, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("How to try it").font(HQFont.section).foregroundStyle(t.text).padding(.top, Space.sm)
                    Text("npm install && npm run dev").font(HQFont.mono).foregroundStyle(t.text)
                        .padding(Space.sm).background(t.raised, in: RoundedRectangle(cornerRadius: Radius.sm))
                    Text("Open questions").font(HQFont.section).foregroundStyle(t.text).padding(.top, Space.sm)
                    Text("The opening hours are placeholders. Tell Writer the real ones and they'll update the page.")
                        .font(HQFont.body).foregroundStyle(t.text).frame(width: 460, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("Checklist").font(HQFont.section).foregroundStyle(t.text)
                    ForEach(phases, id: \.0) { p in
                        HStack(spacing: Space.sm) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(t.primary)
                            Text(p.0).font(HQFont.body).foregroundStyle(t.text)
                        }
                    }
                    Text("Team").font(HQFont.section).foregroundStyle(t.text).padding(.top, Space.sm)
                    HStack(spacing: Space.xs) {
                        ForEach(["Product", "Tech lead", "Designer", "Dev", "Dev 2", "QA"], id: \.self) { Avatar(who: $0, scale: 2) }
                    }
                }
            }
        }
        .padding(Space.xl)
        .frame(width: 860)
        .background(t.surface)
    }
}

// MARK: Staff window

struct StaffView: View {
    @Environment(\.theme) private var t
    let rows: [(String, String, String, String)] = [
        ("CEO", "Orchestrator", "Claude Code · Opus", "Plan only"),
        ("Product", "Product lead", "Claude Code · Opus", "Write docs"),
        ("Tech lead", "Tech lead", "Claude Code · Opus", "Read + review"),
        ("Dev", "Developer", "Claude Code · Sonnet", "Write code"),
        ("Dev 2", "Developer", "Claude Code · Sonnet", "Write code"),
        ("Designer", "Designer", "Claude Code · Sonnet", "Write code"),
        ("QA", "QA", "Claude Code · Sonnet", "Run tests"),
        ("Researcher", "Researcher", "Claude Code · Sonnet", "Read + web"),
        ("Writer", "Writer / Sales", "Claude Code · Sonnet", "Write docs"),
        ("Intern", "Intern", "Claude Code · Haiku", "Write docs"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("Staff").font(HQFont.title).foregroundStyle(t.text)
                Text("10 employees · 3 can work at once").font(HQFont.body).foregroundStyle(t.muted)
                Spacer()
                Button { } label: { Label("Hire", systemImage: "plus") }.buttonStyle(PrimaryButton())
            }
            HStack(spacing: Space.lg) {
                cli("claude", "2.1.353", true)
                cli("codex", "off until gate 4", false)
                cli("gemini", "off until gate 4", false)
                cli("gstack", "1.104.0.0", true)
            }
            Hairline()
            HStack {
                Text("Name").frame(width: 170, alignment: .leading)
                Text("Brain").frame(width: 170, alignment: .leading)
                Text("Permission").frame(width: 120, alignment: .leading)
                Spacer()
            }.font(HQFont.label).foregroundStyle(t.muted).padding(.horizontal, Space.sm)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(spacing: 0) {
                        HStack(spacing: Space.sm) {
                            Avatar(who: r.0, scale: 2)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(r.0).font(HQFont.headline).foregroundStyle(t.text)
                                Text(r.1).font(HQFont.label).foregroundStyle(t.muted)
                            }
                        }.frame(width: 170, alignment: .leading)
                        Text(r.2).font(HQFont.body).foregroundStyle(t.text).frame(width: 170, alignment: .leading)
                        Badge(text: r.3).frame(width: 120, alignment: .leading)
                        Spacer()
                        Text("Edit").font(HQFont.body).foregroundStyle(t.primary)
                    }
                    .padding(.horizontal, Space.sm).padding(.vertical, 6)
                    .background(i == 3 ? t.selectedRow : .clear, in: RoundedRectangle(cornerRadius: Radius.sm))
                    if i < rows.count - 1 { Hairline() }
                }
            }
        }
        .padding(Space.xl)
        .frame(width: 720)
        .background(t.surface)
    }

    func cli(_ name: String, _ detail: String, _ ok: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Image(systemName: ok ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(ok ? t.primary : t.muted)
            Text(name).font(HQFont.headline).foregroundStyle(t.text)
            Text(detail).font(HQFont.mono).foregroundStyle(t.muted)
        }
    }
}

#Preview("Main window") { Themed { MainWindowView() } }
#Preview("Main window, dark") { Themed { MainWindowView() }.preferredColorScheme(.dark) }
#Preview("Inspector") { Themed { InspectorView() } }
#Preview("Task board") { Themed { TaskBoardView() } }
#Preview("Inbox") { Themed { InboxView() } }
#Preview("Inbox, empty") { Themed { InboxView(empty: true) } }
#Preview("Report") { Themed { ReportView() } }
#Preview("Staff") { Themed { StaffView() } }
