import SwiftUI
import WebKit

/// An employee's HTML page as saved. It runs no script, loads nothing that isn't a file, reads only their folder, keeps
/// nothing, and goes nowhere when a link is clicked.
struct WebPreview: NSViewRepresentable {
    let page: URL
    let root: URL
    /// A new save loads the page again.
    let saved: Date

    /// Blocks every load, then allows files again.
    static let rules = """
        [{"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
         {"trigger": {"url-filter": "^file:"}, "action": {"type": "ignore-previous-rules"}}]
        """

    @MainActor static func configuration() async throws -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let list = try await WKContentRuleListStore.default()?.compileContentRuleList(
            forIdentifier: "local.hq.files-only", encodedContentRuleList: rules)
        guard let list else { throw CocoaError(.featureUnsupported) }
        configuration.userContentController.add(list)
        return configuration
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        var web: WKWebView?
        var shown: (page: URL, saved: Date)?
        var loading: Task<Void, Never>?
        var root: URL?

        /// Only the page itself, from its own folder.
        func webView(
            _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
            preferences: WKWebpagePreferences
        ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
            preferences.allowsContentJavaScript = false
            let path = action.request.url?.standardizedFileURL.path ?? ""
            let isTheirs =
                action.request.url?.isFileURL == true
                && root.map { path.hasPrefix($0.standardizedFileURL.path + "/") } == true
            return (isTheirs && action.navigationType != .linkActivated ? .allow : .cancel, preferences)
        }

        func show(_ page: URL, _ root: URL, _ saved: Date, in frame: NSView) {
            guard shown?.page != page || shown?.saved != saved else { return }
            shown = (page, saved)
            self.root = root
            loading?.cancel()
            loading = Task {
                if web == nil {
                    // Without its rules nothing is shown at all.
                    guard let configuration = try? await WebPreview.configuration(), !Task.isCancelled else { return }
                    let web = WKWebView(frame: frame.bounds, configuration: configuration)
                    web.navigationDelegate = self
                    web.autoresizingMask = [.width, .height]
                    frame.addSubview(web)
                    self.web = web
                }
                web?.loadFileURL(page, allowingReadAccessTo: root)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView {
        let frame = NSView()
        context.coordinator.show(page, root, saved, in: frame)
        return frame
    }
    func updateNSView(_ frame: NSView, context: Context) { context.coordinator.show(page, root, saved, in: frame) }
    static func dismantleNSView(_ frame: NSView, coordinator: Coordinator) {
        coordinator.loading?.cancel()
        coordinator.web?.stopLoading()
    }
}
