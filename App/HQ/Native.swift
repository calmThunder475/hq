import SwiftUI

/// Something that waits for the owner, as macOS draws a group: the sign, what it is, and what to do about it.
struct NeedsYouCard<Content: View>: View {
    let title: String
    var about: String?
    /// Who asks, when it's one person.
    var asker: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    NeedsYouSymbol().font(.title).accessibilityLabel("Needs you")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                        if let about { Text(about).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    if let asker { Face(who: asker) }
                }
                content()
            }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }
}

/// An empty page, always the same: one line that helps, and one button (owner change 22).
struct EmptyPage: View {
    let line: String
    let symbol: String
    var button: (title: String, act: () -> Void)?

    init(_ line: String, _ symbol: String, _ title: String? = nil, _ act: @escaping () -> Void = {}) {
        (self.line, self.symbol) = (line, symbol)
        button = title.map { ($0, act) }
    }

    var body: some View {
        ContentUnavailableView {
            Label(line, systemImage: symbol)
        } actions: {
            if let button { Button(button.title, action: button.act) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EnvironmentValues {
    /// Of several cards on a page only the first has a prominent button.
    @Entry var isMainCard = true
}

struct MainButton: ViewModifier {
    @Environment(\.isMainCard) private var isMain
    func body(content: Content) -> some View {
        if isMain { content.buttonStyle(.borderedProminent) } else { content }
    }
}

/// The one sign for "waits for you", in the system's orange.
struct NeedsYouSymbol: View {
    var body: some View {
        Image(systemName: "exclamationmark.circle.fill").symbolRenderingMode(.palette)
            .foregroundStyle(.white, .orange)
    }
}

/// A message inside a page: a symbol, the words and at most one or two buttons.
struct InlineMessage<Words: View, Buttons: View>: View {
    let symbol: String
    let tint: Color
    var meaning = ""
    @ViewBuilder let words: () -> Words
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        GroupBox {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol).foregroundStyle(tint).accessibilityLabel(meaning)
                    .accessibilityHidden(meaning.isEmpty)
                words().frame(maxWidth: .infinity, alignment: .leading)
                buttons()
            }
            .padding(4)
        }
        .accessibilityElement(children: .contain)
    }
}

/// One page of a setup, laid out like macOS's own setup assistants: a symbol, a title, a few words, a grouped form, and the
/// buttons along the bottom. Every page has the same size, so nothing jumps between them.
struct SetupPage<Content: View, Leading: View, Buttons: View>: View {
    let symbol: String
    let title: String
    let words: String
    @ViewBuilder let content: () -> Content
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 44)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint).frame(height: 56).accessibilityHidden(true)
                Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(words).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 48).padding(.top, 28)
            Form(content: content).formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                leading()
                Spacer()
                buttons()
            }
            .controlSize(.large).padding(20)
        }
        .frame(width: 600, height: 580)
    }
}

/// A sheet that asks for one thing: a title, a few words and a grouped form, with Cancel and the action where macOS puts
/// them. Esc cancels and Return does it.
struct AskSheet<Content: View, Action: View>: View {
    let title: String
    var words: String?
    var cancel = "Cancel"
    var width: CGFloat = 480
    @ViewBuilder let content: () -> Content
    @ViewBuilder let action: () -> Action
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if let words { Text(words).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 20).padding(.top, 20)
            // As tall as what it holds, so it never scrolls.
            Form(content: content).formStyle(.grouped).scrollContentBackground(.hidden)
                .scrollDisabled(true).scrollIndicators(.never).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(cancel, role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                action().mainButton().keyboardShortcut(.defaultAction)
            }
            .controlSize(.large).padding([.horizontal, .bottom], 20)
        }
        .frame(width: width)
    }
}
