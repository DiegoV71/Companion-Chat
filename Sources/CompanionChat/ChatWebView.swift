import AppKit
import WebKit

@MainActor
final class ChatWebView: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    nonisolated static let homeURL = URL(string: "https://chatgpt.com/")!
    nonisolated static let codexURL = URL(string: "https://chatgpt.com/codex/cloud")!

    let container = NSView()
    private(set) var view: WKWebView
    var onFailure: ((String) -> Void)?
    var onLoad: (() -> Void)?
    var onConversationURLChange: ((URL?) -> Void)?
    var onUnhandledEscape: (() -> Void)?
    var onComposerColorChange: ((ComposerColor?) -> Void)?
    var isChoosingAttachment: Bool { openFilePanel != nil }

    private var lastChatURL = homeURL
    private var failedChatURL: URL?
    private var interfaceLanguage: AppLanguage
    private var localeCookieUpdate: Task<Void, Never>?
    private var needsLanguageRefresh = false
    private var openFilePanel: NSOpenPanel?
    private var popupWindows: [ObjectIdentifier: NSPanel] = [:]
    private var urlObservation: NSKeyValueObservation?
    private var activatedLink: (url: URL, expires: ContinuousClock.Instant)?
    private var recovery = WebProcessRecovery()
    private var pendingRecovery: Task<Void, Never>?
    private var isClearingSession = false
    private lazy var downloads = WebDownloads { [weak self] message in self?.onFailure?(message) }

    private static let chatHosts: Set<String> = ["chatgpt.com", "www.chatgpt.com"]
    private static let signInHosts: Set<String> = [
        "auth.openai.com", "auth0.openai.com", "chat.openai.com", "setup.auth.openai.com",
        "accounts.google.com", "appleid.apple.com", "account.apple.com",
        "login.microsoftonline.com", "login.live.com", "account.live.com",
        "login.microsoft.com", "setup.workos.com"
    ]

    init(dataStore: WKWebsiteDataStore? = nil, language: AppLanguage = L10n.effectiveLanguage) {
        interfaceLanguage = language
        view = Self.makeWebView(dataStore: dataStore ?? .default())
        super.init()
        mountWebView()
    }

    private static func makeWebView(dataStore: WKWebsiteDataStore) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController.addUserScript(WKUserScript(
            source: escapeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: linkActivationScript, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: ComposerColor.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        return WKWebView(frame: .zero, configuration: configuration)
    }

    private func mountWebView() {
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsLinkPreview = false
        view.allowsBackForwardNavigationGestures = true
        urlObservation = view.observe(\.url, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                onConversationURLChange?(conversationURL)
                refreshPageLanguage()
            }
        }
        let pageMessages = PageMessageHandler(owner: self)
        for name in Self.pageMessageNames {
            view.configuration.userContentController.add(pageMessages, contentWorld: .defaultClient, name: name)
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    func load(_ url: URL) {
        guard Self.isChatURL(url), !isClearingSession else { return }
        cancelRecovery()
        recovery.reset()
        navigate(to: url)
    }

    private func navigate(to url: URL) {
        failedChatURL = nil
        lastChatURL = url
        view.load(URLRequest(url: url))
    }

    func retry() {
        guard !isClearingSession else { return }
        cancelRecovery()
        recovery.reset()
        if failedChatURL == nil, let url = view.url, Self.isAllowedURL(url) {
            view.reload()
        } else {
            navigate(to: failedChatURL ?? lastChatURL)
        }
    }

    var canGoBack: Bool { !isClearingSession && popupWindows.isEmpty && view.canGoBack }
    var canGoForward: Bool { !isClearingSession && popupWindows.isEmpty && view.canGoForward }

    func goBack() {
        guard canGoBack else { return }
        cancelRecovery()
        view.goBack()
    }

    func goForward() {
        guard canGoForward else { return }
        cancelRecovery()
        view.goForward()
    }

    func clearWebSession(including other: ChatWebView? = nil) async throws {
        let pages = [self] + (other.map { [$0] } ?? [])
        guard !pages.contains(where: { $0.isClearingSession }) else { throw SessionError.clearInProgress }
        let dataStore = view.configuration.websiteDataStore
        for page in pages {
            page.prepareForSessionClear()
        }
        for page in pages {
            await page.downloads.cancelAll()
            await page.localeCookieUpdate?.value
        }
        await dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        for page in pages { page.isClearingSession = false }
        navigate(to: Self.homeURL)
    }

    private func prepareForSessionClear() {
        isClearingSession = true
        openFilePanel?.cancel(nil)
        cancelRecovery()
        recovery.reset()
        for popup in Array(popupWindows.values) {
            if let webView = popup.contentView?.subviews.compactMap({ $0 as? WKWebView }).first {
                webView.stopLoading()
                webView.navigationDelegate = nil
                webView.uiDelegate = nil
            }
            close(popup)
        }
        let dataStore = view.configuration.websiteDataStore
        replaceWebView(using: dataStore)
    }

    private enum SessionError: LocalizedError {
        case clearInProgress

        var errorDescription: String? { L10n.text("Веб-сеанс уже очищается.") }
    }

    private func replaceWebView(using dataStore: WKWebsiteDataStore) {
        urlObservation = nil
        activatedLink = nil
        needsLanguageRefresh = false
        onComposerColorChange?(nil)
        view.stopLoading()
        view.navigationDelegate = nil
        view.uiDelegate = nil
        for name in Self.pageMessageNames {
            view.configuration.userContentController.removeScriptMessageHandler(forName: name, contentWorld: .defaultClient)
        }
        view.loadHTMLString("", baseURL: nil)
        view.removeFromSuperview()
        view = Self.makeWebView(dataStore: dataStore)
        mountWebView()
    }

    var conversationURL: URL? {
        view.url.flatMap(Self.conversationURL(from:))
    }

    static func resumeURL(from url: URL, forCodex: Bool) -> URL? {
        if !forCodex, let conversation = conversationURL(from: url) { return conversation }
        guard isChatURL(url), var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !hasTemporaryMode(components) else { return nil }
        if !forCodex { return components.percentEncodedPath == "/" ? homeURL : nil }

        let segments = components.percentEncodedPath.split(separator: "/")
        guard segments.count > 1, segments.first == "codex",
              segments.allSatisfy({ isPathIdentifier($0) }) else { return nil }
        components.host = "chatgpt.com"
        components.port = nil
        components.query = nil
        components.fragment = nil
        return components.url
    }

    static func conversationURL(from url: URL) -> URL? {
        guard isChatURL(url), var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !hasTemporaryMode(components) else { return nil }

        var path = components.percentEncodedPath.dropFirst()
        if path.last == "/" { path = path.dropLast() }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        switch segments.count {
        case 2:
            if segments[0] == "local" {
                guard UUID(uuidString: String(segments[1])) != nil else { return nil }
            } else {
                guard segments[0] == "c", isPathIdentifier(segments[1]) else { return nil }
            }
        case 4:
            guard segments[0] == "g", isPathIdentifier(segments[1]),
                  segments[2] == "c", isPathIdentifier(segments[3]) else { return nil }
        default:
            return nil
        }

        components.scheme = "https"
        components.host = "chatgpt.com"
        components.port = nil
        components.percentEncodedPath = "/" + path
        components.query = nil
        components.fragment = nil
        return components.url
    }

    func focusComposer() {
        guard let url = view.url, Self.isChatURL(url), popupWindows.isEmpty else { return }
        view.window?.makeFirstResponder(view)
        let script = """
        \(Self.composerPrelude)
        if (composer?.getClientRects().length && composer.isContentEditable) composer.focus();
        """
        Task { [weak self] in
            guard let self else { return }
            _ = try? await view.callAsyncJavaScript(script, contentWorld: .defaultClient)
        }
    }

    func canReset() async -> Bool {
        guard let url = view.url, Self.isChatURL(url), !view.isLoading, popupWindows.isEmpty, openFilePanel == nil else {
            return false
        }
        let script = """
        \(Self.composerPrelude)
        const form = composer?.closest('form');
        const profile = document.querySelector('[data-testid="accounts-profile-button"], [data-testid="profile-menu-button"]');
        const controls = form?.querySelector('#composer-submit-button, [data-testid="send-button"], [data-testid="voice-mode-button"], [data-testid="composer-speech-button"]');
        if (!composer?.isContentEditable || !form || !profile || !controls) return false;
        \(Self.idleComposerChecks)
        return true;
        """
        guard (try? await view.callAsyncJavaScript(script, contentWorld: .defaultClient)) as? Bool == true
        else { return false }
        return view.url == url && !view.isLoading && popupWindows.isEmpty && openFilePanel == nil
    }

    func setInterfaceLanguage(_ language: AppLanguage) {
        guard interfaceLanguage != language else { return }
        interfaceLanguage = language
        needsLanguageRefresh = true
        refreshPageLanguage()
    }

    func refreshPageLanguage() {
        guard needsLanguageRefresh, !isClearingSession, !view.isLoading, view.window != nil,
              popupWindows.isEmpty, openFilePanel == nil,
              let url = view.url, Self.isChatURL(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !Self.hasTemporaryMode(components) else { return }
        let language = interfaceLanguage
        let script = """
        \(Self.composerPrelude)
        if (document.documentElement.lang === locale) return 'current';
        const messages = document.querySelector('[data-message-author-role]');
        if (!composer) {
            if (location.pathname !== '/' || messages) return false;
            const fields = document.querySelectorAll('input:not([type="hidden"]), textarea, [contenteditable="true"]');
            return !Array.from(fields).some(field => field.getClientRects().length &&
                ((field.value ?? field.textContent).trim() || field.files?.length));
        }
        if (Array.from(document.querySelectorAll('dialog[open], [role="dialog"][aria-modal="true"]'))
            .some(dialog => dialog.getClientRects().length)) return false;
        const form = composer.closest('form');
        const profile = document.querySelector('[data-testid="accounts-profile-button"], [data-testid="profile-menu-button"]');
        if (!savedConversation && !profile && messages) return false;
        \(Self.idleComposerChecks)
        return true;
        """
        Task { [weak self, weak page = view] in
            guard let self, let page else { return }
            let result = try? await page.callAsyncJavaScript(
                script, arguments: [
                    "locale": language.chatGPTLocale, "savedConversation": Self.conversationURL(from: url) != nil
                ], contentWorld: .defaultClient
            )
            guard needsLanguageRefresh, !isClearingSession, interfaceLanguage == language, page === view, page.url == url,
                  !page.isLoading, page.window != nil, popupWindows.isEmpty, openFilePanel == nil else { return }
            if result as? String == "current" {
                needsLanguageRefresh = false
            } else if result as? Bool == true {
                needsLanguageRefresh = false
                page.reloadFromOrigin()
            }
        }
    }

    private func applyLocaleCookie(in webView: WKWebView) async {
        let previousUpdate = localeCookieUpdate
        let update = Task { [weak self] in
            await previousUpdate?.value
            guard let self, !isClearingSession, webView === view else { return }
            let store = webView.configuration.websiteDataStore.httpCookieStore
            let cookies = await store.allCookies().filter {
                $0.name == "oai-locale" && Self.chatHosts.contains($0.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
            }
            let locale = interfaceLanguage.chatGPTLocale
            if cookies.count == 1, let cookie = cookies.first,
               cookie.domain == ".chatgpt.com", cookie.path == "/", cookie.value == locale { return }
            for cookie in cookies where cookie.domain != ".chatgpt.com" || cookie.path != "/" {
                await store.deleteCookie(cookie)
            }
            if let cookie = HTTPCookie(properties: [
                .name: "oai-locale", .value: locale, .domain: ".chatgpt.com", .path: "/", .secure: "TRUE",
                .expires: Date().addingTimeInterval(365 * 24 * 60 * 60)
            ]) {
                await store.setCookie(cookie)
            }
        }
        localeCookieUpdate = update
        await update.value
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard !isClearingSession, let url = action.request.url else { return .cancel }
        if Self.isChatInitiatedDownload(action, to: url) {
            return .download
        }
        if isExternalLink(action, to: url) {
            // WebKit forwards new-window requests to the UI delegate.
            if action.targetFrame == nil { return .allow }
            openExternalLink(url)
            return .cancel
        }
        if webView === view, action.navigationType == .other, action.targetFrame?.isMainFrame == true,
           let link = activatedLink, link.url == url, .now < link.expires,
           action.request.httpMethod == "GET", Self.isChatSource(action.sourceFrame) {
            openExternalLink(url)
            return .cancel
        }
        if action.targetFrame?.isMainFrame == false {
            return url.scheme == "https" || url.absoluteString == "about:blank" ? .allow : .cancel
        }
        if Self.isAllowedURL(url) {
            if webView === view, action.targetFrame?.isMainFrame == true, Self.isChatURL(url) {
                await applyLocaleCookie(in: webView)
                return !isClearingSession && webView === view ? .allow : .cancel
            }
            return .allow
        }
        if url.absoluteString == "about:blank", hasTrustedSource(action),
           action.targetFrame == nil || webView !== view {
            return .allow
        }
        return .cancel
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard !isClearingSession else { return .cancel }
        guard webView === view, navigationResponse.isForMainFrame,
              let url = navigationResponse.response.url,
              Self.isChatURL(url) || Self.isFileHost(url) else { return .allow }
        let response = navigationResponse.response as? HTTPURLResponse
        if let status = response?.statusCode, !(200..<300).contains(status) { return .allow }
        let disposition = response?.value(forHTTPHeaderField: "Content-Disposition")
            .flatMap { $0.split(separator: ";", maxSplits: 1).first }?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return disposition == "attachment" || !navigationResponse.canShowMIMEType ? .download : .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        downloads.begin(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        downloads.begin(download)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard !isClearingSession, action.targetFrame == nil, hasTrustedSource(action), let url = action.request.url else {
            return nil
        }
        guard Self.isAllowedURL(url) || url.absoluteString == "about:blank" else {
            // WebKit only permits script-opened windows after user interaction with this preference disabled.
            if isExternalLink(action, to: url) ||
                (webView === view && action.navigationType == .other &&
                 !webView.configuration.preferences.javaScriptCanOpenWindowsAutomatically &&
                 action.request.httpMethod == "GET" && Self.isWebURL(url) &&
                 Self.isChatSource(action.sourceFrame)) {
                openExternalLink(url)
            }
            return nil
        }

        let popup = WKWebView(frame: .zero, configuration: configuration)
        popup.navigationDelegate = self
        popup.uiDelegate = self
        popup.allowsLinkPreview = false

        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 570, height: 680),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.text("Вход в ChatGPT")
        let closeButton = NSButton(title: L10n.text("Закрыть"), target: self, action: #selector(closePopup(_:)))
        closeButton.keyEquivalent = "\u{1B}"
        let header = NSView()
        header.addSubview(closeButton)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            closeButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            closeButton.topAnchor.constraint(equalTo: header.topAnchor, constant: 8),
            closeButton.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -8)
        ])
        let content = NSStackView(views: [header, popup])
        content.orientation = .vertical
        content.spacing = 0
        content.alignment = .leading
        NSLayoutConstraint.activate([
            header.widthAnchor.constraint(equalTo: content.widthAnchor),
            popup.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])
        window.contentView = content
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.level = .floating
        window.center()
        popupWindows[ObjectIdentifier(popup)] = window

        if let parent = webView.window, parent.attachedSheet == nil {
            parent.beginSheet(window)
        } else {
            window.makeKeyAndOrderFront(nil)
        }
        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let window = popupWindows[ObjectIdentifier(webView)] {
            close(window)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel,
              let identifier = popupWindows.first(where: { $0.value === panel })?.key else { return }
        popupWindows.removeValue(forKey: identifier)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.sheetParent?.endSheet(sender)
        return true
    }

    @objc private func closePopup(_ sender: NSButton) {
        if let window = sender.window {
            close(window)
        }
    }

    private func close(_ window: NSWindow) {
        window.sheetParent?.endSheet(window)
        window.close()
    }

    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo
    ) async -> [URL]? {
        guard !isClearingSession, openFilePanel == nil, webView === view, Self.isChatSource(frame),
              webView.window?.isVisible == true, let pageURL = webView.url else { return nil }

        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.level = .modalPanel
        openFilePanel = panel
        defer { openFilePanel = nil }
        let result = await panel.begin()
        guard result == .OK, !isClearingSession, webView === view, webView.url == pageURL else { return nil }
        return panel.urls
    }

    func focusOpenFilePanel() -> Bool {
        guard let openFilePanel, openFilePanel.isVisible else { return false }
        openFilePanel.makeKeyAndOrderFront(nil)
        return true
    }

    func webView(
        _ webView: WKWebView,
        decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo,
        type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        guard !isClearingSession, webView === view else { return .deny }
        return WebDownloads.mediaCapturePermission(origin: origin, frame: frame, pageURL: webView.url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === view else { return }
        activatedLink = nil
        if webView.url.map(Self.isChatURL) != true {
            onComposerColorChange?(nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === view else { return }
        if let url = webView.url, Self.isChatURL(url) {
            lastChatURL = url
        }
        failedChatURL = nil
        onLoad?()
        refreshPageLanguage()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        reportFailure(in: webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        reportFailure(in: webView, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === view else {
            webViewDidClose(webView)
            return
        }
        guard !isClearingSession, pendingRecovery == nil else { return }
        failedChatURL = webView.url.flatMap { Self.isChatURL($0) ? $0 : nil } ?? lastChatURL
        guard let delay = recovery.nextDelay(), let failedChatURL else {
            onFailure?(L10n.text("Веб-страница ChatGPT остановилась. Попробуйте загрузить её снова."))
            return
        }
        pendingRecovery = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            pendingRecovery = nil
            guard !isClearingSession else { return }
            if view.url == failedChatURL, view.reload() != nil {
                return
            }
            navigate(to: failedChatURL)
        }
    }

    private func cancelRecovery() {
        pendingRecovery?.cancel()
        pendingRecovery = nil
    }

    private func reportFailure(in webView: WKWebView, error: any Error) {
        let details = error as NSError
        guard details.domain == NSURLErrorDomain, details.code != NSURLErrorCancelled else { return }
        if webView !== view {
            webViewDidClose(webView)
            onFailure?(L10n.text("Не удалось загрузить страницу входа. Попробуйте войти снова."))
            return
        }
        let failedURL = details.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        failedChatURL = failedURL.flatMap { Self.isChatURL($0) ? $0 : nil } ?? lastChatURL
        onFailure?(L10n.text("Не удалось загрузить ChatGPT. Проверьте подключение и повторите попытку."))
    }

    private func hasTrustedSource(_ action: WKNavigationAction) -> Bool {
        guard let host = Self.secureSourceHost(action.sourceFrame) else { return false }
        return Self.chatHosts.contains(host) || Self.signInHosts.contains(host)
    }

    private static func isChatInitiatedDownload(_ action: WKNavigationAction, to url: URL) -> Bool {
        let isFileLink = action.navigationType == .linkActivated && isFileHost(url)
        guard (isFileLink || action.shouldPerformDownload), isChatSource(action.sourceFrame) else { return false }
        if isFileLink { return true }
        switch url.scheme?.lowercased() {
        case "blob", "data": return true
        case "https": return isHTTPS(url)
        default: return false
        }
    }

    private static func isChatSource(_ frame: WKFrameInfo) -> Bool {
        secureSourceHost(frame).map(chatHosts.contains) ?? false
    }

    private static func secureSourceHost(_ frame: WKFrameInfo) -> String? {
        let origin = frame.securityOrigin
        guard frame.isMainFrame, origin.protocol.lowercased() == "https",
              origin.port == 0 || origin.port == 443, !origin.host.isEmpty else { return nil }
        return origin.host.lowercased()
    }

    private static func isFileHost(_ url: URL) -> Bool {
        guard isHTTPS(url), url.port == nil || url.port == 443, let host = url.host?.lowercased() else {
            return false
        }
        return host.hasSuffix(".oaiusercontent.com")
    }

    private func isExternalLink(_ action: WKNavigationAction, to url: URL) -> Bool {
        action.navigationType == .linkActivated && hasTrustedSource(action) &&
            Self.isWebURL(url) && !Self.isAllowedURL(url)
    }

    private func openExternalLink(_ url: URL) {
        if activatedLink?.url == url { activatedLink = nil }
        Self.openInDefaultBrowser(url)
    }

    static func openInDefaultBrowser(_ url: URL) {
        let workspace = NSWorkspace.shared
        guard let scheme = url.scheme?.lowercased(),
              let schemeURL = URL(string: "\(scheme):"),
              let browser = workspace.urlForApplication(toOpen: schemeURL) else {
            workspace.open(url)
            return
        }
        workspace.open([url], withApplicationAt: browser, configuration: NSWorkspace.OpenConfiguration())
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return false
        }
        return url.host?.isEmpty == false && url.user == nil && url.password == nil
    }

    private static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && isWebURL(url)
    }

    private static func isChatURL(_ url: URL) -> Bool {
        isHTTPS(url) && (url.port == nil || url.port == 443) &&
            chatHosts.contains(url.host?.lowercased() ?? "")
    }

    private static func isAllowedURL(_ url: URL) -> Bool {
        isHTTPS(url) && (url.port == nil || url.port == 443) &&
            (isChatURL(url) || signInHosts.contains(url.host?.lowercased() ?? ""))
    }

    private static func hasTemporaryMode(_ components: URLComponents) -> Bool {
        (components.queryItems ?? []).contains { item in
            let key = item.name.lowercased()
            let value = item.value?.lowercased()
            if key == "mode" && value == "temporary" { return true }
            return ["temporary-chat", "temporary_chat", "temporarychat", "temporary"].contains(key)
                && value != "false" && value != "0"
        }
    }

    private static func isPathIdentifier(_ value: Substring) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy(conversationPathCharacters.contains)
    }

    private static let conversationPathCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"
    )

    private static let composerPrelude = """
        if (location.origin !== 'https://chatgpt.com' && location.origin !== 'https://www.chatgpt.com') return false;
        const composer = document.getElementById('prompt-textarea');
        """

    private static let escapeMessage = "companionUnhandledEscape"
    private static let linkActivationMessage = "companionLinkActivation"
    private static let pageMessageNames = [escapeMessage, linkActivationMessage, ComposerColor.messageName]
    private static let linkActivationScript = """
    window.addEventListener('click', event => {
      if (!event.isTrusted || event.button !== 0) return;
      const link = event.composedPath().find(node => node instanceof HTMLAnchorElement && node.hasAttribute('href'));
      const href = link && !link.hasAttribute('download') ? link.href : '';
      window.webkit.messageHandlers.companionLinkActivation.postMessage(href);
    }, true);
    """

    private static let idleComposerChecks = """
        if ((composer.value ?? composer.textContent).trim() || composer.querySelector('img, video, audio')) return false;
        if (form?.querySelector('[data-testid="send-button"]:enabled')) return false;
        if (Array.from(form?.querySelectorAll('input[type="file"]') ?? []).some(input => input.files?.length)) return false;
        if (form?.querySelector('[data-testid*="attachment"], [data-testid*="file-preview"], [data-testid*="file-thumbnail"], img[src^="blob:"], [role="progressbar"]')) return false;
        if (document.querySelector('[data-testid="stop-button"], [data-testid="composer-stop-button"], [data-is-streaming="true"], [aria-label="Stop generating"], [aria-label="Stop streaming"]')) return false;
        """
    private static let escapeScript = """
    if (location.origin === 'https://chatgpt.com' || location.origin === 'https://www.chatgpt.com') {
      const popupSelector = 'dialog[open], [role="dialog"], [role="alertdialog"], [aria-modal="true"], [role="menu"], [role="listbox"]' +
        (CSS.supports('selector(:popover-open)') ? ', [popover]:popover-open' : '');
      const blocking = () => document.fullscreenElement ||
        [...document.querySelectorAll(popupSelector)]
          .some(element => element.getClientRects().length && getComputedStyle(element).visibility === 'visible');
      window.addEventListener('keydown', event => {
        if (!event.isTrusted || event.key !== 'Escape' || event.repeat || event.isComposing ||
            event.altKey || event.ctrlKey || event.metaKey || event.shiftKey || blocking()) return;
        setTimeout(() => {
          if (!event.defaultPrevented && !blocking()) {
            window.webkit.messageHandlers.companionUnhandledEscape.postMessage(null);
          }
        }, 0);
      }, true);
    }
    """

    private final class PageMessageHandler: NSObject, WKScriptMessageHandler {
        private weak var owner: ChatWebView?

        init(owner: ChatWebView) { self.owner = owner }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let owner, !owner.isClearingSession, message.webView === owner.view,
                  ChatWebView.isChatSource(message.frameInfo) else { return }
            switch message.name {
            case ChatWebView.escapeMessage:
                if owner.popupWindows.isEmpty { owner.onUnhandledEscape?() }
            case ChatWebView.linkActivationMessage:
                if let address = message.body as? String, let destination = URL(string: address),
                   ChatWebView.isWebURL(destination), !ChatWebView.isAllowedURL(destination),
                   !ChatWebView.isFileHost(destination) {
                    owner.activatedLink = (destination, .now.advanced(by: .seconds(1)))
                } else {
                    owner.activatedLink = nil
                }
            case ComposerColor.messageName:
                if let color = ComposerColor.decode(message.body) {
                    owner.onComposerColorChange?(color)
                }
            default:
                break
            }
        }
    }
}

struct WebProcessRecovery {
    private var firstAttempt: ContinuousClock.Instant?
    private var attempts = 0

    mutating func nextDelay(now: ContinuousClock.Instant = .now) -> Duration? {
        if firstAttempt.map({ $0.duration(to: now) >= .seconds(30) }) ?? true {
            firstAttempt = now
            attempts = 0
        }
        guard attempts < 2 else { return nil }
        attempts += 1
        return attempts == 1 ? .milliseconds(350) : .milliseconds(900)
    }

    mutating func reset() {
        firstAttempt = nil
        attempts = 0
    }
}
