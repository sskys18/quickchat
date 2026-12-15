// Owns the floating ChatGPT panel and the web view inside it. The page stays loaded while hidden, so the
// conversation and any unsent text survive every show and hide.
import AppKit
import WebKit

/// Why the panel went away.
enum HideReason: String {
    case toggle
    case escape
    case blur
}

/// A borderless-looking floating panel that can take keyboard focus without activating QuickChat.
private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class OverlayController: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private let panel: OverlayPanel
    private let webView: WKWebView
    private var escapeMonitor: Any?
    private var hiddenAt: Date?
    private var blankCheck: Task<Void, Never>?
    private var retried = false
    private lazy var retryButton = NSButton(title: "Reload ChatGPT", target: self, action: #selector(retryLoad))
    /// Hidden at least this long, the next show starts a fresh conversation.
    nonisolated static let freshChatAfter: TimeInterval = 10 * 60

    override init() {
        let config = WKWebViewConfiguration()
        // The default store persists to QuickChat's own container, so the ChatGPT login survives restarts.
        config.websiteDataStore = .default()
        // A plain WKWebView user agent lacks the Safari token; some sign-in pages refuse it.
        config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        config.userContentController.addUserScript(WKUserScript(
            source: PageScripts.keepEffortLocal, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: config)
        panel = OverlayPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        super.init()
        panel.title = "QuickChat"
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setFrameAutosaveName("QuickChatPanel")
        panel.contentView = webView
        retryButton.isHidden = true
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        webView.addSubview(retryButton)
        NSLayoutConstraint.activate([
            retryButton.centerXAnchor.constraint(equalTo: webView.centerXAnchor),
            retryButton.centerYAnchor.constraint(equalTo: webView.centerYAnchor),
        ])
        panel.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        if !panel.setFrameUsingName("QuickChatPanel") { panel.center() }
    }

    /// Loads ChatGPT in Chat mode so the first press is immediate.
    func load() async {
        let cookie = HTTPCookie(properties: [
            .domain: "chatgpt.com", .path: "/", .name: "codex_composer_mode", .value: "chat", .secure: "TRUE",
            .expires: Date().addingTimeInterval(31_536_000),
        ])!
        await webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie)
        webView.load(URLRequest(url: URL(string: "https://chatgpt.com/")!))
    }

    func toggle() async throws {
        if panel.isVisible { hide(.toggle); return }
        try await show()
    }

    /// Starts a new conversation with ChatGPT's own control, then shows the panel if it is hidden.
    func newChat() async throws {
        if !panel.isVisible { try await show() }
        _ = try await webView.callAsyncJavaScript(PageScripts.newChat, contentWorld: .page)
    }

    private func show() async throws {
        let started = Date()
        placeOnMouseScreen()
        panel.makeKeyAndOrderFront(nil)
        if !webView.isLoading && retryButton.isHidden { checkForBlankPage() }
        installEscapeMonitor()
        // Signed out or still loading: show the page as it is, so the owner can sign in or watch it load.
        let state = PageState(reported: try? await webView.callAsyncJavaScript(PageScripts.prepare, contentWorld: .page))
        let fresh = Self.wantsFreshChat(hiddenAt: hiddenAt, now: started)
        hiddenAt = nil
        if state == .ready {
            // A draft left in the composer counts as ongoing work, so it is never discarded.
            let draft = (try? await webView.callAsyncJavaScript(PageScripts.composerHasText, contentWorld: .page)) as? Bool
            let script = fresh && draft == false ? PageScripts.newChat : PageScripts.focusComposer
            _ = try? await webView.callAsyncJavaScript(script, contentWorld: .page)
        }
        log("panel shown (\(state.rawValue)\(fresh ? ", fresh chat" : "")) in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
    }

    /// Opens on the screen under the pointer; the saved frame alone reopens it on whichever display it last used.
    private func placeOnMouseScreen() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              !screen.visibleFrame.contains(panel.frame) else { return }
        let area = screen.visibleFrame
        let w = min(panel.frame.width, area.width), h = min(panel.frame.height, area.height)
        panel.setFrame(NSRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h), display: false)
    }

    private func hide(_ reason: HideReason) {
        guard panel.isVisible else { return }
        removeEscapeMonitor()
        panel.orderOut(nil)
        hiddenAt = Date()
        log("panel hidden (\(reason.rawValue))")
    }

    /// Escape hides the panel unless one of ChatGPT's own menus or dialogs is open; then the page gets it.
    private func installEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, event.window === self.panel else { return event }
            Task { @MainActor in
                let popup = try? await self.webView.callAsyncJavaScript(
                    "return !!document.querySelector('[role=\"menu\"], [role=\"dialog\"], [role=\"listbox\"]')",
                    contentWorld: .page)
                if popup as? Bool != true { self.hide(.escape) }
            }
            return event
        }
    }

    private func removeEscapeMonitor() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) { hide(.blur) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide(.toggle)
        return false
    }

    // MARK: WKNavigationDelegate, WKUIDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        blankCheck?.cancel()
        retryButton.isHidden = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        checkForBlankPage()
    }

    private func checkForBlankPage() {
        blankCheck?.cancel()
        blankCheck = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(8))
                guard let self, !webView.isLoading, webView.url?.host == "chatgpt.com" else { return }
                // A missing model picker alone does not mean the page is blank.
                let result = try await webView.evaluateJavaScript("""
                    document.readyState === 'complete' && !!document.body &&
                    !document.body.innerText.trim() &&
                    !document.querySelector('input, textarea, [contenteditable], iframe, button, video, canvas')
                    """)
                guard !Task.isCancelled, !webView.isLoading, let blank = result as? Bool else { return }
                if !blank { retried = false; return }
                log("empty ChatGPT document after load")
                if retried { retryButton.isHidden = false; return }
                retried = true
                retryLoad()
            } catch {
                if !Task.isCancelled { log("blank page check failed: \((error as NSError).code)") }
            }
        }
    }

    @objc private func retryLoad() {
        if webView.url?.host == "chatgpt.com" {
            webView.reloadFromOrigin()
        } else {
            Task { await load() }
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showLoadFailure(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showLoadFailure(error)
    }

    private func showLoadFailure(_ error: Error) {
        let failure = error as NSError
        guard failure.domain != NSURLErrorDomain || failure.code != NSURLErrorCancelled else { return }
        log("navigation failed: \(failure.domain) \(failure.code)")
        retryButton.isHidden = false
    }

    /// ChatGPT and its sign-in pages stay in the panel; any other link opens in the default browser.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, action.targetFrame?.isMainFrame ?? true,
              action.navigationType == .linkActivated, !Self.staysInPanel(url)
        else { return .allow }
        NSWorkspace.shared.open(url)
        return .cancel
    }

    /// Pages that ask for a new window (sign-in popups, links with target=_blank) load in place or in the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        if Self.staysInPanel(url) { webView.load(action.request) } else { NSWorkspace.shared.open(url) }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        log("web content process ended; reloading")
        webView.reload()
    }

    nonisolated static func wantsFreshChat(hiddenAt: Date?, now: Date) -> Bool {
        guard let hiddenAt else { return false }
        return now.timeIntervalSince(hiddenAt) >= freshChatAfter
    }

    /// Hosts that belong to ChatGPT or its sign-in flow.
    nonisolated static func staysInPanel(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host else { return false }
        return ["chatgpt.com", "openai.com", "auth0.com", "accounts.google.com", "appleid.apple.com", "login.live.com",
                "login.microsoftonline.com"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
