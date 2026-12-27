import AppKit
import WebKit

@MainActor
final class ChatWebView: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    nonisolated static let homeURL = URL(string: "https://chatgpt.com/")!
    nonisolated static let temporaryChatURL = URL(string: "https://chatgpt.com/?temporary-chat=true")!
    nonisolated static let codexURL = URL(string: "https://chatgpt.com/codex/cloud")!

    enum ExternalPromptResult: String {
        case sent
        case notReady
        case blocked
        case insertedWithoutSending
        case uncertain
    }

    private struct NavigationCompletion {
        let navigation: WKNavigation
        let destination: URL
        let callback: (Bool) -> Void
    }

    let container = ChatPageContainer()
    private(set) var view: WKWebView
    private(set) var navigationStamp = UUID()
    var onFailure: ((String) -> Void)?
    var onDownloadFailure: ((String) -> Void)?
    var onDownloadSuccess: ((URL) -> Void)?
    var onLoad: (() -> Void)?
    var onConversationURLChange: ((URL?) -> Void)?
    var onSiteCodexModeChange: ((Bool) -> Void)?
    var onUnhandledEscape: (() -> Void)?
    var onPageColorsChange: ((ChatPageColors?) -> Void)?
    var isChoosingAttachment: Bool { openFilePanel != nil }

    private var lastChatURL = homeURL
    private var failedChatURL: URL?
    private var interfaceLanguage: AppLanguage
    private var localeCookieUpdate: Task<Void, Never>?
    private var needsLanguageRefresh = false
    private var openFilePanel: NSOpenPanel?
    private var popupWindows: [ObjectIdentifier: NSPanel] = [:]
    private var imagePreview: ChatImagePreview?
    private var urlObservation: NSKeyValueObservation?
    private var activatedLink: (url: URL, expires: ContinuousClock.Instant)?
    private var recovery = WebProcessRecovery()
    private var pendingRecovery: Task<Void, Never>?
    private var isClearingSession = false
    private var microphonePermissionAlert: NSAlert?
    private var isDiscarded = false
    private var hasPresentedPage = false
    private var initialNavigation: WKNavigation?
    private var navigationCompletion: NavigationCompletion?
    private var firstPaintToken: UUID?
    private var firstPaintDeadline: Task<Void, Never>?
    private var firstPaintSnapshotRequested = false
    private var firstPaintAppearanceDeadline: ContinuousClock.Instant?
    private var pendingPageColors: ChatPageColors?
    private lazy var downloads = WebDownloads(
        onFailure: { [weak self] message in self?.onDownloadFailure?(message) },
        onSuccess: { [weak self] url in self?.onDownloadSuccess?(url) }
    )

    private static let chatHosts: Set<String> = ["chatgpt.com", "www.chatgpt.com"]
    private static let rememberedMicrophoneHostsKey = "rememberedMicrophoneHosts"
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
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshPageScripts),
            name: PageScript.preferencesChanged, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshDictationAudio),
            name: ChatDictationAudio.preferencesChanged, object: nil
        )
    }

    private static func makeWebView(dataStore: WKWebsiteDataStore) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController.addUserScript(WKUserScript(
            source: ChatDictationAudio.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: escapeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: ChatImagePreview.script,
            injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: linkActivationScript, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: ChatPageColors.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: ChatScrollbarStyle.script + "\n" + ChatTranscriptScrollbar.script,
            injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: ChatTranscriptFollow.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: ChatSiteMode.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient
        ))
        return WKWebView(frame: .zero, configuration: configuration)
    }

    func setSiteCodexMode(_ enabled: Bool) async -> Bool {
        guard !isClearingSession, let url = view.url, Self.isChatURL(url) else { return false }
        return (try? await view.callAsyncJavaScript(
            "return globalThis.companionChatSetSiteMode?.(enabled) ?? false;",
            arguments: ["enabled": enabled], in: nil, contentWorld: .defaultClient
        )) as? Bool == true
    }

    @objc private func refreshPageScripts() {
        guard !isClearingSession, let url = view.url, Self.isChatURL(url) else { return }
        let scripts = PageScript.available.filter { $0.isEnabled(in: .standard) }
        view.callAsyncJavaScript(
            PageScript.deactivateSource, arguments: ["enabledIDs": scripts.map(\.id)],
            in: nil, in: PageScript.contentWorld, completionHandler: nil
        )
        for script in scripts {
            guard let source = try? script.activationSource() else { continue }
            view.callAsyncJavaScript(
                source, arguments: ["id": script.id, "label": script.title],
                in: nil, in: PageScript.contentWorld, completionHandler: nil
            )
        }
    }

    @objc private func refreshDictationAudio() {
        guard !isClearingSession, let url = view.url, Self.isChatURL(url) else { return }
        view.callAsyncJavaScript(
            "globalThis.companionSetDictationEchoCancellation?.(enabled);",
            arguments: ["enabled": UserDefaults.standard.bool(forKey: ChatDictationAudio.preferenceKey)],
            in: nil, in: .page, completionHandler: nil
        )
    }

    var canStartDictation: Bool {
        guard !isClearingSession, let url = view.url, Self.isChatURL(url) else { return false }
        return !url.path.hasPrefix("/codex") && popupWindows.isEmpty && !isChoosingAttachment
    }

    func startDictation() {
        view.callAsyncJavaScript(
            "globalThis.companionStartDictation?.();",
            arguments: [:], in: nil, in: .page, completionHandler: nil
        )
    }

    private func mountWebView() {
        view.navigationDelegate = self
        view.uiDelegate = self
        view.focusRingType = .none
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
        container.addWebContent(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    func load(_ url: URL, onCompletion: ((Bool) -> Void)? = nil) {
        guard Self.isChatURL(url), !isClearingSession else {
            onCompletion?(false)
            return
        }
        cancelRecovery()
        recovery.reset()
        navigate(to: url, onCompletion: onCompletion)
    }

    private func navigate(to url: URL, onCompletion: ((Bool) -> Void)? = nil) {
        invalidateNavigation()
        failedChatURL = nil
        lastChatURL = url
        beginInitialLoadIfNeeded()
        let navigation = view.load(URLRequest(url: url))
        guard let onCompletion else { return }
        guard let navigation else {
            onCompletion(false)
            return
        }
        navigationCompletion = NavigationCompletion(navigation: navigation, destination: url, callback: onCompletion)
    }

    private func finishNavigationCompletion(success: Bool) {
        guard let completion = navigationCompletion else { return }
        navigationCompletion = nil
        completion.callback(success)
    }

    private func invalidateNavigation() {
        navigationStamp = UUID()
        finishNavigationCompletion(success: false)
    }

    private func cancelNavigationCompletion(unless navigation: WKNavigation?) {
        if let completion = navigationCompletion, completion.navigation !== navigation {
            finishNavigationCompletion(success: false)
        }
    }

    func retry() {
        guard !isClearingSession else { return }
        cancelRecovery()
        recovery.reset()
        if failedChatURL == nil, let url = view.url, Self.isAllowedURL(url) {
            invalidateNavigation()
            beginInitialLoadIfNeeded()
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
        invalidateNavigation()
        beginInitialLoadIfNeeded()
        view.goBack()
    }

    func goForward() {
        guard canGoForward else { return }
        cancelRecovery()
        invalidateNavigation()
        beginInitialLoadIfNeeded()
        view.goForward()
    }

    private func beginInitialLoadIfNeeded() {
        guard !hasPresentedPage else { return }
        cancelFirstPaintWait()
        initialNavigation = nil
        pendingPageColors = nil
        container.setLoadingState(.loading)
    }

    private func cancelFirstPaintWait() {
        firstPaintToken = nil
        firstPaintDeadline?.cancel()
        firstPaintDeadline = nil
        firstPaintSnapshotRequested = false
        firstPaintAppearanceDeadline = nil
    }

    private func waitForFirstPaint(in webView: WKWebView, navigation: WKNavigation?) {
        guard !hasPresentedPage, initialNavigation === navigation else { return }
        cancelFirstPaintWait()
        let token = UUID()
        firstPaintToken = token
        firstPaintAppearanceDeadline = .now.advanced(by: .milliseconds(850))
        firstPaintDeadline = Task { [weak self, weak webView] in
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            guard let webView else { return }
            self?.requestFirstPaintSnapshot(in: webView, token: token)
        }
        // A finished navigation can still be waiting for WebKit to deliver its first frame.
        // Start the snapshot from a native deadline if a hidden window pauses animation frames.
        let script = """
        return await new Promise(resolve => {
            requestAnimationFrame(() => requestAnimationFrame(() => resolve(true)));
        });
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { [weak self, weak webView] result in
            guard let webView, case .success(let value) = result, value as? Bool == true else { return }
            self?.requestFirstPaintSnapshot(in: webView, token: token)
        }
    }

    private func requestFirstPaintSnapshot(in webView: WKWebView, token: UUID) {
        guard isAwaitingFirstPaint(in: webView, token: token), !firstPaintSnapshotRequested else { return }
        firstPaintSnapshotRequested = true
        firstPaintDeadline?.cancel()
        firstPaintDeadline = nil
        snapshotFirstPaint(in: webView, token: token, retry: true)
    }

    private func snapshotFirstPaint(in webView: WKWebView, token: UUID, retry: Bool) {
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.snapshotWidth = 16
        webView.takeSnapshot(with: configuration) { [weak self, weak webView] image, _ in
            guard let self, let webView, isAwaitingFirstPaint(in: webView, token: token) else { return }
            let incompleteAppearance = image.map { self.needsAppearanceRetry(for: $0, in: webView) } ?? false
            if incompleteAppearance || (image == nil && retry) {
                retryFirstPaintSnapshot(in: webView, token: token, retryOnFailure: image != nil && retry)
                return
            }
            // If WebKit cannot take a snapshot, its themed backing color remains beneath the page.
            presentFirstPage()
        }
    }

    private func retryFirstPaintSnapshot(in webView: WKWebView, token: UUID, retryOnFailure: Bool) {
        firstPaintDeadline = Task { [weak self, weak webView] in
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard let self, let webView, isAwaitingFirstPaint(in: webView, token: token) else { return }
            snapshotFirstPaint(in: webView, token: token, retry: retryOnFailure)
        }
    }

    private func needsAppearanceRetry(for image: NSImage, in webView: WKWebView) -> Bool {
        guard let deadline = firstPaintAppearanceDeadline, ContinuousClock.now < deadline,
              let url = webView.url, Self.isChatURL(url),
              let backing = webView.underPageBackgroundColor?.usingColorSpace(.sRGB),
              max(backing.redComponent, backing.greenComponent, backing.blueComponent) < 0.5,
              let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data)
        else { return false }

        // A uniformly pale snapshot in a dark panel can precede ChatGPT's theme application.
        // Sample the whole viewport so light pages with actual visible content are not held up.
        var paleSamples = 0
        var samples = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: max(1, bitmap.pixelsHigh / 12)) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: max(1, bitmap.pixelsWide / 8)) {
                guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent) >= 0.96 {
                    paleSamples += 1
                }
                samples += 1
            }
        }
        return samples > 0 && paleSamples * 100 >= samples * 96
    }

    private func isAwaitingFirstPaint(in webView: WKWebView, token: UUID) -> Bool {
        webView === view && firstPaintToken == token && !isClearingSession
    }

    private func presentFirstPage() {
        cancelFirstPaintWait()
        initialNavigation = nil
        hasPresentedPage = true
        onPageColorsChange?(pendingPageColors)
        pendingPageColors = nil
        container.setLoadingState(.presented)
    }

    func clearWebSession(
        including other: ChatWebView? = nil, extras: [ChatWebView] = [], otherModePages: [ChatWebView] = []
    ) async throws {
        var pages = [self]
        for page in [other].compactMap({ $0 }) + extras + otherModePages where !pages.contains(where: { $0 === page }) {
            pages.append(page)
        }
        guard !pages.contains(where: { $0.isClearingSession }) else { throw SessionError.clearInProgress }
        UserDefaults.standard.removeObject(forKey: Self.rememberedMicrophoneHostsKey)
        let dataStore = view.configuration.websiteDataStore
        for page in pages {
            page.prepareForSessionClear()
        }
        for page in pages {
            await page.downloads.cancelAll()
            await page.localeCookieUpdate?.value
        }
        await dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        for page in pages where !page.isDiscarded {
            page.isClearingSession = false
            if page === self || extras.contains(where: { $0 === page }) {
                page.navigate(to: Self.homeURL)
            }
        }
    }

    func discard() async {
        guard !isDiscarded else { return }
        isDiscarded = true
        prepareForSessionClear()
        await downloads.cancelAll()
        await localeCookieUpdate?.value
    }

    func requestImagePreviewClose() -> Bool {
        guard let imagePreview else { return false }
        setImagePreviewOpen(false)
        imagePreview.requestClose()
        return true
    }

    private func setImagePreviewOpen(_ open: Bool) {
        guard open else {
            guard let preview = imagePreview else { return }
            preview.dismiss { [weak self, weak preview] in
                guard let self, let preview, imagePreview === preview else { return }
                stopObservingPreviewWindow(preview.sourceWindow)
                imagePreview = nil
            }
            return
        }
        guard hasPresentedPage, let window = container.window as? CompanionPanel,
              window.isVisible, let screen = window.screen else { return }
        if let imagePreview {
            imagePreview.open()
            return
        }
        let preview = ChatImagePreview(window: window, screen: screen, view: view, container: container)
        imagePreview = preview
        NotificationCenter.default.addObserver(
            self, selector: #selector(previewSourceVisibilityChanged(_:)),
            name: NSWindow.didChangeOcclusionStateNotification, object: window
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(previewSourceWillClose(_:)), name: NSWindow.willCloseNotification, object: window
        )
        preview.open()
    }

    @objc private func previewSourceVisibilityChanged(_ notification: Notification) {
        guard let source = notification.object as? NSWindow, !source.isVisible else { return }
        closeImagePreview()
    }

    @objc private func previewSourceWillClose(_ notification: Notification) {
        closeImagePreview()
    }

    private func closeImagePreview() {
        guard let preview = imagePreview else { return }
        imagePreview = nil
        stopObservingPreviewWindow(preview.sourceWindow)
        preview.cancel()
    }

    private func stopObservingPreviewWindow(_ source: NSWindow?) {
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: source)
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: source)
    }

    private func prepareForSessionClear() {
        isClearingSession = true
        closeImagePreview()
        if let sheet = microphonePermissionAlert?.window, let parent = sheet.sheetParent {
            parent.endSheet(sheet, returnCode: .abort)
        }
        invalidateNavigation()
        cancelFirstPaintWait()
        initialNavigation = nil
        hasPresentedPage = false
        container.setLoadingState(isDiscarded ? .placeholder : .loading)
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
        urlObservation = nil
        activatedLink = nil
        needsLanguageRefresh = false
        onPageColorsChange?(nil)
        view.stopLoading()
        view.navigationDelegate = nil
        view.uiDelegate = nil
        for name in Self.pageMessageNames {
            view.configuration.userContentController.removeScriptMessageHandler(forName: name, contentWorld: .defaultClient)
        }
        view.loadHTMLString("", baseURL: nil)
        view.removeFromSuperview()
        guard !isDiscarded else { return }
        let dataStore = view.configuration.websiteDataStore
        view = Self.makeWebView(dataStore: dataStore)
        mountWebView()
    }

    private enum SessionError: LocalizedError {
        case clearInProgress

        var errorDescription: String? { L10n.text("Веб-сеанс уже очищается.") }
    }

    var conversationURL: URL? {
        view.url.flatMap(Self.conversationURL(from:))
    }

    var isTemporaryChat: Bool {
        guard let url = view.url, Self.isChatURL(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return Self.hasTemporaryMode(components)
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
        let currentView = view
        guard let url = currentView.url, Self.isChatURL(url), !currentView.isLoading,
              popupWindows.isEmpty, openFilePanel == nil else {
            return false
        }
        let script = """
        \(Self.composerPrelude)
        const form = composer?.closest('form');
        const profile = document.querySelector('[data-testid="accounts-profile-button"], [data-testid="profile-menu-button"]');
        const controls = form?.querySelector('#composer-submit-button, [data-testid="send-button"], [data-testid="voice-mode-button"], [data-testid="composer-speech-button"]');
        if (!composer?.isContentEditable || !form || !profile || !controls) return false;
        \(Self.unsavedWorkChecks)
        return !hasUnsavedWork;
        """
        guard (try? await currentView.callAsyncJavaScript(script, contentWorld: .defaultClient)) as? Bool == true
        else { return false }
        return currentView === view && currentView.url == url && !currentView.isLoading &&
            popupWindows.isEmpty && openFilePanel == nil
    }

    func hasUnsavedWork() async -> Bool {
        let currentView = view
        guard !isClearingSession, let url = currentView.url, Self.isChatURL(url) else { return false }
        let script = """
        \(Self.composerPrelude)
        if (location.href !== expectedURL) return false;
        const form = composer?.closest('form');
        \(Self.unsavedWorkChecks)
        return Boolean(hasUnsavedWork);
        """
        guard (try? await currentView.callAsyncJavaScript(
            script, arguments: ["expectedURL": url.absoluteString], contentWorld: .defaultClient
        )) as? Bool == true else { return false }
        return currentView === view && currentView.url == url && !isClearingSession
    }

    func insertSelection(_ text: String) async -> Bool {
        let currentView = view
        guard !isClearingSession, let url = currentView.url, Self.isChatURL(url), !currentView.isLoading,
              !url.path.hasPrefix("/codex"), currentView.window?.isVisible == true,
              popupWindows.isEmpty, openFilePanel == nil else { return false }
        let script = """
        \(Self.composerPrelude)
        if (location.href !== expectedURL || !composer?.isContentEditable || !composer.getClientRects().length) {
            return false;
        }
        composer.focus();
        if (document.activeElement !== composer) return false;
        \(Self.composerSelection)
        if (!moveCursorToComposerEnd()) return false;
        const draft = composer.innerText.trim();
        // Use the browser's edit command so the web editor observes the edit and can undo it.
        return document.execCommand('insertText', false, draft ? '\\n' + text : text);
        """
        return (try? await currentView.callAsyncJavaScript(
            script, arguments: ["expectedURL": url.absoluteString, "text": text], contentWorld: .defaultClient
        )) as? Bool == true
    }

    func submitExternalPrompt(_ text: String) async -> ExternalPromptResult {
        let currentView = view
        guard let url = currentView.url, Self.isChatURL(url), !url.path.hasPrefix("/codex"),
              canSubmitExternalPrompt(in: currentView, at: url) else { return .notReady }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .blocked }

        let arguments = ["expectedURL": url.absoluteString, "text": text, "token": UUID().uuidString]
        let stage = """
        \(Self.composerPrelude)
        if (location.href !== expectedURL || !document.hasFocus() ||
            !composer?.isContentEditable || !composer.getClientRects().length) return 'notReady';
        const form = composer.closest('form');
        if (!form) return 'notReady';
        function hasExistingWork() {
            \(Self.unsavedWorkChecks)
            return Boolean(hasUnsavedWork);
        }
        if (hasExistingWork()) return 'blocked';
        composer.focus();
        \(Self.composerSelection)
        if (document.activeElement !== composer || !moveCursorToComposerEnd()) return 'notReady';
        if (hasExistingWork()) return 'blocked';
        if (!document.execCommand('insertText', false, text)) return 'uncertain';
        globalThis.companionChatExternalPrompt = {
            token, composer: new WeakRef(composer), expires: performance.now() + 1000
        };
        return 'staged';
        """
        let staged = (try? await currentView.callAsyncJavaScript(
            stage, arguments: arguments, contentWorld: .defaultClient
        )) as? String
        guard staged == "staged" else { return staged.flatMap(ExternalPromptResult.init(rawValue:)) ?? .uncertain }

        let submit = """
        \(Self.composerPrelude)
        const staged = globalThis.companionChatExternalPrompt;
        if (location.href !== expectedURL || !document.hasFocus() || !staged ||
            staged.token !== token || staged.composer.deref() !== composer || performance.now() > staged.expires ||
            document.activeElement !== composer) return 'insertedWithoutSending';
        const form = composer.closest('form');
        if (!form) return 'insertedWithoutSending';
        \(Self.composerPendingActivityChecks)
        const normalizeLineEndings = value => value.replace(/\\r\\n?/g, '\\n');
        const insertedText = normalizeLineEndings(composer.innerText);
        const expectedText = normalizeLineEndings(text);
        // A terminal newline can create an extra empty line for the caret in WebKit.
        const matchesText = insertedText === expectedText ||
            (expectedText.endsWith('\\n') && insertedText === expectedText + '\\n');
        if (hasPendingActivity || !matchesText) return 'insertedWithoutSending';

        const send = form.querySelector('button[data-testid="send-button"]:enabled:not([aria-disabled="true"])');
        if (!send?.getClientRects().length || getComputedStyle(send).visibility !== 'visible') return 'waiting';
        delete globalThis.companionChatExternalPrompt;
        send.click();
        return 'sent';
        """
        // The web editor may replace its controls on the render after the input event.
        // Recheck the window and composer before allowing any click, and never retry a failed evaluation.
        for attempt in 0..<8 {
            if attempt > 0 {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return .insertedWithoutSending }
            }
            guard canSubmitExternalPrompt(in: currentView, at: url) else { return .insertedWithoutSending }
            let result = (try? await currentView.callAsyncJavaScript(
                submit, arguments: arguments, contentWorld: .defaultClient
            )) as? String
            if result != "waiting" { return result.flatMap(ExternalPromptResult.init(rawValue:)) ?? .uncertain }
        }
        return .insertedWithoutSending
    }

    private func canSubmitExternalPrompt(in webView: WKWebView, at url: URL) -> Bool {
        !Task.isCancelled && !isClearingSession && hasPresentedPage && pendingRecovery == nil &&
            webView === view && webView.url == url && !webView.isLoading && webView.window?.isKeyWindow == true &&
            popupWindows.isEmpty && openFilePanel == nil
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
        \(Self.unsavedWorkChecks)
        return !hasUnsavedWork;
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
                invalidateNavigation()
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
        registerDownload(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        registerDownload(download)
    }

    private func registerDownload(_ download: WKDownload) {
        guard !isClearingSession else {
            Task { _ = await download.cancel() }
            return
        }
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
        let decision = WebDownloads.mediaCapturePermission(origin: origin, frame: frame, pageURL: webView.url)
        guard decision == .prompt, type == .microphone else { return decision }

        let host = origin.host.lowercased()
        let defaults = UserDefaults.standard
        let key = Self.rememberedMicrophoneHostsKey
        if defaults.stringArray(forKey: key)?.contains(host) == true { return .grant }
        guard let window = webView.window, window.isVisible, microphonePermissionAlert == nil else { return .deny }

        let stamp = navigationStamp
        let alert = NSAlert()
        alert.messageText = String(format: L10n.text("Разрешить сайту %@ использовать микрофон?"), host)
        alert.informativeText = L10n.text("Разрешение сохранится для этого сайта.")
        alert.addButton(withTitle: L10n.text("Разрешить"))
        alert.addButton(withTitle: L10n.text("Не разрешать"))
        microphonePermissionAlert = alert
        defer { microphonePermissionAlert = nil }
        let response = await alert.beginSheetModal(for: window)
        guard response == .alertFirstButtonReturn, !isClearingSession, webView === view,
              navigationStamp == stamp,
              WebDownloads.mediaCapturePermission(origin: origin, frame: frame, pageURL: webView.url) == .prompt
        else { return .deny }
        var hosts = defaults.stringArray(forKey: key) ?? []
        if !hosts.contains(host) {
            hosts.append(host)
            defaults.set(hosts, forKey: key)
        }
        return .grant
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard webView === view, !isClearingSession else { return }
        closeImagePreview()
        navigationStamp = UUID()
        cancelNavigationCompletion(unless: navigation)
        guard !hasPresentedPage else { return }
        beginInitialLoadIfNeeded()
        initialNavigation = navigation
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === view else { return }
        cancelNavigationCompletion(unless: navigation)
        if hasPresentedPage {
            hasPresentedPage = false
            beginInitialLoadIfNeeded()
            initialNavigation = navigation
        }
        activatedLink = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === view else { return }
        refreshDictationAudio()
        if let url = webView.url, Self.isChatURL(url) {
            lastChatURL = url
        }
        failedChatURL = nil
        waitForFirstPaint(in: webView, navigation: navigation)
        onLoad?()
        refreshPageLanguage()
        refreshPageScripts()
        if let completion = navigationCompletion, completion.navigation === navigation {
            let destinationPath = completion.destination.path.isEmpty ? "/" : completion.destination.path
            let matchesDestination = webView.url.map { url in
                Self.isChatURL(url) && (url.path.isEmpty ? "/" : url.path) == destinationPath
            } ?? false
            finishNavigationCompletion(success: matchesDestination)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        reportFailure(in: webView, navigation: navigation, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        reportFailure(in: webView, navigation: navigation, error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === view else {
            webViewDidClose(webView)
            return
        }
        closeImagePreview()
        invalidateNavigation()
        guard !isClearingSession, pendingRecovery == nil else { return }
        hasPresentedPage = false
        beginInitialLoadIfNeeded()
        failedChatURL = webView.url.flatMap { Self.isChatURL($0) ? $0 : nil } ?? lastChatURL
        guard let delay = recovery.nextDelay(), let failedChatURL else {
            container.setLoadingState(.placeholder)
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

    private func reportFailure(in webView: WKWebView, navigation: WKNavigation?, error: any Error) {
        if webView === view, let completion = navigationCompletion, completion.navigation === navigation {
            finishNavigationCompletion(success: false)
        }
        let details = error as NSError
        let isNetworkFailure = details.domain == NSURLErrorDomain
        if isNetworkFailure, details.code == NSURLErrorCancelled { return }
        if webView !== view {
            guard isNetworkFailure else { return }
            webViewDidClose(webView)
            onFailure?(L10n.text("Не удалось загрузить страницу входа. Попробуйте войти снова."))
            return
        }
        let isInitialFailure = !hasPresentedPage && initialNavigation === navigation
        guard isNetworkFailure || isInitialFailure else { return }
        if isInitialFailure {
            cancelFirstPaintWait()
            initialNavigation = nil
            container.setLoadingState(.placeholder)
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
        const visibleEditors = [...document.querySelectorAll(
            'main form .ProseMirror[role="textbox"][contenteditable="true"]'
        )].filter(editor => editor.getClientRects().length);
        const composer = document.getElementById('prompt-textarea') ??
            (visibleEditors.length === 1 ? visibleEditors[0] : null);
        """

    private static let composerSelection = """
        function moveCursorToComposerEnd() {
            const selection = document.getSelection();
            if (!selection) return false;
            const range = document.createRange();
            range.selectNodeContents(composer);
            range.collapse(false);
            selection.removeAllRanges();
            selection.addRange(range);
            return true;
        }
        """

    private static let escapeMessage = "companionUnhandledEscape"
    private static let linkActivationMessage = "companionLinkActivation"
    private static let pageMessageNames = [
        escapeMessage, linkActivationMessage, ChatPageColors.messageName, ChatSiteMode.messageName,
        ChatImagePreview.messageName
    ]
    private static let linkActivationScript = """
    window.addEventListener('click', event => {
      if (!event.isTrusted || event.button !== 0) return;
      const link = event.composedPath().find(node => node instanceof HTMLAnchorElement && node.hasAttribute('href'));
      const href = link && !link.hasAttribute('download') ? link.href : '';
      window.webkit.messageHandlers.companionLinkActivation.postMessage(href);
    }, true);
    """

    private static let composerPendingActivityChecks = """
        const hasPendingActivity =
            composer?.querySelector('img, video, audio') ||
            Array.from(form?.querySelectorAll('input[type="file"]') ?? []).some(input => input.files?.length) ||
            form?.querySelector('[data-testid*="attachment"]:not([data-testid*="button"]):not(input), [data-testid*="file-preview"], [data-testid*="file-thumbnail"], img[src^="blob:"], [role="progressbar"]') ||
            document.querySelector('[data-testid="stop-button"], [data-testid="composer-stop-button"], [data-is-streaming="true"], [aria-label="Stop generating"], [aria-label="Stop streaming"]');
        """
    private static let unsavedWorkChecks = """
        \(composerPendingActivityChecks)
        const hasUnsavedWork = hasPendingActivity ||
            (composer?.value ?? composer?.textContent ?? '').trim().length > 0 ||
            form?.querySelector('[data-testid="send-button"]:enabled');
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
                if owner.imagePreview == nil && owner.popupWindows.isEmpty { owner.onUnhandledEscape?() }
            case ChatImagePreview.messageName:
                if let open = message.body as? Bool { owner.setImagePreviewOpen(open) }
                else if message.body as? String == "closing" { owner.setImagePreviewOpen(false) }
            case ChatWebView.linkActivationMessage:
                if let address = message.body as? String, let destination = URL(string: address),
                   ChatWebView.isWebURL(destination), !ChatWebView.isAllowedURL(destination),
                   !ChatWebView.isFileHost(destination) {
                    owner.activatedLink = (destination, .now.advanced(by: .seconds(1)))
                } else {
                    owner.activatedLink = nil
                }
            case ChatPageColors.messageName:
                if let color = ChatPageColors.decode(message.body) {
                    if owner.hasPresentedPage {
                        owner.onPageColorsChange?(color)
                    } else {
                        owner.pendingPageColors = color
                    }
                }
            case ChatSiteMode.messageName:
                if let isCodex = message.body as? Bool {
                    owner.onSiteCodexModeChange?(isCodex)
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
