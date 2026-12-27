import AppKit
import WebKit

@MainActor
final class ExtraChatPanel: NSObject, NSWindowDelegate {
    private enum Mode {
        case chat, codex

        var homeURL: URL { self == .chat ? ChatWebView.homeURL : ChatWebView.codexURL }
    }

    private enum DownloadNotice {
        case saved(URL)
        case failed(String)
    }

    private struct PagePresentation {
        var colors: ChatPageColors?
        var notice: String?
        var download: DownloadNotice?
    }

    private struct WindowDrag {
        let frame: NSRect
        let pointer: NSPoint
        let canSnap: Bool
        let startingScreenFrame: NSRect?
        let startingAdjacentFrame: NSRect?
        var moved = false
        var snap = PanelSnapHysteresis()
    }

    private struct ShowRequest {
        let parentFrame: NSRect
        let focus: Bool
        let reposition: Bool
    }

    let number: Int
    let regularPage: ChatWebView
    private(set) var codexPage: ChatWebView?
    var page: ChatWebView { webPage(for: mode) ?? regularPage }
    var isCodexMode: Bool { mode == .codex }
    private let window = CompanionPanel()
    private let onClose: () -> Void
    private let onHide: () -> Void
    private weak var panelActionTarget: AnyObject?
    private let switchModeAction: Selector
    private let newInstanceAction: Selector
    private let temporaryInstanceAction: Selector
    private var language: AppLanguage
    private var controlsPlacement: PanelControlsPlacement
    private var panelContent: CompanionPanelContent?
    private var instanceName: String?
    private var mode: Mode = .chat
    private var siteCodexMode = false
    private var pagePresentations: [Mode: PagePresentation] = [:]
    private var shortcutHints: (close: String?, expand: String?, newChat: String?) = (nil, nil, nil)
    private let pageNoticeLabel = NSTextField(labelWithString: "")
    private let downloadNoticeLabel = NSTextField(labelWithString: "")
    private lazy var retryButton = NSButton(title: "", target: self, action: #selector(requestReload))
    private lazy var revealButton = NSButton(title: "", target: self, action: #selector(revealDownload))
    private lazy var dismissButton = NSButton(title: "", target: self, action: #selector(dismissDownloadNotice))
    private lazy var pageNoticeRow = makeNoticeRow([pageNoticeLabel, retryButton])
    private lazy var downloadNoticeRow = makeNoticeRow([downloadNoticeLabel, revealButton, dismissButton])
    private lazy var notices: NSStackView = {
        let stack = NSStackView(views: [pageNoticeRow, downloadNoticeRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        for row in [pageNoticeRow, downloadNoticeRow] {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }()
    private var needsPlacement = true
    private var hasPlacedWindow = false
    private var primaryDisplayFrame: NSRect?
    private var hiddenAt: Date?
    private var resetCheck: Task<Void, Never>?
    private var pendingShow: ShowRequest?
    private var isTerminated = false
    private var isCheckingNavigation = false
    private var frameBeforeExpansion: NSRect?
    private var liveResizeStartSize: NSSize?
    private var windowDrag: WindowDrag?
    private let visibilityAnimation = PanelVisibilityAnimation()
    private lazy var snapPreview = PanelSnapPreview(owner: window)

    var isKeyWindow: Bool { window.isKeyWindow }
    var isVisible: Bool { window.isVisible }
    var isConcealing: Bool { visibilityAnimation.isConcealing }
    var isBusy: Bool { window.attachedSheet != nil || page.isChoosingAttachment }
    var canChangeMode: Bool { !isTerminated && !isBusy && !isCheckingNavigation }
    var frame: NSRect { window.frame }
    var normalFrame: NSRect { frameBeforeExpansion ?? window.chatFrame }
    var neighboringFrames: (() -> [NSRect])?
    var screenSnapFrame: ((NSRect, NSRect?) -> NSRect?)?
    var animationSettings: () -> PanelAnimationSettings = { PanelAnimationSettings() }
    var resetMinutes: () -> Int = { 0 }
    var canNavigate: () -> Bool = { true }
    var prepareNewChat: () -> Bool = { true }
    var onSiteCodexModeChange: ((Bool) -> Void)?
    var onRememberSize: ((NSSize) -> Void)?
    var onBecomeKey: ((ExtraChatPanel) -> Void)?
    var runKeyEquivalent: ((NSEvent) -> Bool)? {
        get { window.runKeyEquivalent }
        set { window.runKeyEquivalent = newValue }
    }

    init(
        number: Int, temporary: Bool, dataStore: WKWebsiteDataStore,
        language: AppLanguage, controlsPlacement: PanelControlsPlacement,
        panelActionTarget: AnyObject, switchModeAction: Selector, newInstanceAction: Selector,
        temporaryInstanceAction: Selector,
        moreMenu: NSMenu, onClose: @escaping () -> Void, onHide: @escaping () -> Void
    ) {
        self.number = number
        regularPage = ChatWebView(dataStore: dataStore, language: language)
        self.language = language
        self.controlsPlacement = controlsPlacement
        self.panelActionTarget = panelActionTarget
        self.switchModeAction = switchModeAction
        self.newInstanceAction = newInstanceAction
        self.temporaryInstanceAction = temporaryInstanceAction
        self.onClose = onClose
        self.onHide = onHide
        super.init()
        window.configureShell(delegate: self)
        window.onDragModifiersChanged = { [weak self] event in self?.handleWindowDrag(event) }
        window.cancelAction = { [weak self] in
            guard let self, !isBusy else { return false }
            if panelContent?.cancelInstanceRename() == true { return true }
            if let responder = window.firstResponder as? NSView, responder.isDescendant(of: page.container) {
                return false
            }
            requestHide()
            return true
        }
        pageNoticeLabel.lineBreakMode = .byTruncatingTail
        downloadNoticeLabel.lineBreakMode = .byTruncatingMiddle
        for label in [pageNoticeLabel, downloadNoticeLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        pageNoticeRow.isHidden = true
        configureContent(moreMenu: moreMenu)
        connectPage(regularPage, for: .chat)
        regularPage.load(temporary ? ChatWebView.temporaryChatURL : ChatWebView.homeURL)
    }

    func show(nextTo primaryFrame: NSRect, focus: Bool, reposition: Bool = false) {
        guard !isTerminated else { return }
        let request = ShowRequest(parentFrame: primaryFrame, focus: focus || pendingShow?.focus == true,
                                  reposition: reposition || pendingShow?.reposition == true)
        let minutes = resetMinutes()
        guard !window.isVisible, minutes > 0, let hiddenAt,
              Date().timeIntervalSince(hiddenAt) >= TimeInterval(minutes) * 60 else {
            cancelResetCheck()
            showWindow(request)
            return
        }
        pendingShow = request
        guard resetCheck == nil else { return }
        let destination = mode.homeURL
        resetCheck = Task { [weak self, page] in
            let shouldReset = await page.canReset()
            guard let self, !Task.isCancelled, !isTerminated, let show = pendingShow else { return }
            resetCheck = nil
            pendingShow = nil
            if shouldReset, !window.isVisible { page.load(destination) }
            showWindow(show)
        }
    }

    private func showWindow(_ request: ShowRequest) {
        let parentFrame = request.parentFrame
        let primaryScreen = NSScreen.screens.first {
            $0.frame.contains(NSPoint(x: parentFrame.midX, y: parentFrame.midY))
        } ?? NSScreen.main
        if needsPlacement || request.reposition || primaryDisplayFrame != primaryScreen?.frame, let primaryScreen {
            let size = hasPlacedWindow ? frame.size : parentFrame.size
            placeWindow(nextTo: parentFrame, size: size, on: primaryScreen)
            needsPlacement = false
            hasPlacedWindow = true
            primaryDisplayFrame = primaryScreen.frame
        }

        hiddenAt = nil
        if request.focus {
            if page.focusOpenFilePanel() { return }
            if let sheet = window.attachedSheet {
                sheet.makeKeyAndOrderFront(nil)
                return
            }
        }
        visibilityAnimation.reveal(window, settings: animationSettings())
        if request.focus {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(page.view)
            page.focusComposer()
        } else {
            window.orderFront(nil)
        }
        page.refreshPageLanguage()
    }

    func hide(onCompletion: (@MainActor @Sendable () -> Void)? = nil) {
        cancelResetCheck()
        guard !isTerminated, !isBusy, window.isVisible, !isConcealing else { return }
        panelContent?.commitInstanceRename()
        cancelWindowDrag()
        let hadFocus = window.isKeyWindow
        visibilityAnimation.conceal(window, settings: animationSettings()) { [weak self] in
            guard let self, !isTerminated else { return }
            let shouldRestoreFocus = hadFocus && window.isKeyWindow && NSApp.isActive
            window.orderOut(nil)
            hiddenAt = Date()
            if let frameBeforeExpansion {
                self.frameBeforeExpansion = nil
                window.setFrame(frameBeforeExpansion, display: false)
                panelContent?.setExpanded(false)
            }
            if shouldRestoreFocus { onCompletion?() }
        }
    }

    private func cancelResetCheck() {
        resetCheck?.cancel()
        resetCheck = nil
        pendingShow = nil
    }

    func invalidatePlacement() {
        needsPlacement = true
    }

    func applyConfiguredSize(_ size: NSSize, preservingExpansion: Bool = false) {
        guard !window.isShowingImagePreview else { return }
        let previous = frameBeforeExpansion ?? window.frame
        let target: NSRect
        if let screen = window.screen ?? NSScreen.main {
            target = WindowPlacement.resizedFrame(previous, to: size, in: screen.visibleFrame)
        } else {
            target = NSRect(x: previous.minX, y: previous.maxY - size.height, width: size.width, height: size.height)
        }
        if preservingExpansion, frameBeforeExpansion != nil {
            frameBeforeExpansion = target
            return
        }
        frameBeforeExpansion = nil
        panelContent?.setExpanded(false)
        window.setFrame(target, display: window.isVisible)
    }

    func setLanguage(_ language: AppLanguage, moreMenu: NSMenu) {
        self.language = language
        regularPage.setInterfaceLanguage(language)
        codexPage?.setInterfaceLanguage(language)
        configureContent(moreMenu: moreMenu)
        if window.isKeyWindow { page.focusComposer() }
    }

    func setControlsPlacement(_ placement: PanelControlsPlacement) {
        controlsPlacement = placement
        panelContent?.setControlsPlacement(placement)
    }

    func setShortcutHints(close: String?, expand: String?, newChat: String?) {
        shortcutHints = (close, expand, newChat)
        panelContent?.setShortcutHints(close: close, expand: expand, newChat: newChat)
    }

    func setCodexMode(_ enabled: Bool) {
        guard !isTerminated, enabled != isCodexMode else { return }
        let showRequest = pendingShow
        cancelResetCheck()
        if enabled, codexPage == nil {
            let codex = ChatWebView(dataStore: regularPage.view.configuration.websiteDataStore, language: language)
            codexPage = codex
            connectPage(codex, for: .codex)
            codex.load(Mode.codex.homeURL)
        }
        panelContent?.commitInstanceRename()
        mode = enabled ? .codex : .chat
        panelContent?.setWebView(page.container)
        updatePagePresentation()
        if window.isKeyWindow {
            window.makeFirstResponder(page.view)
            page.focusComposer()
        }
        if let showRequest {
            show(nextTo: showRequest.parentFrame, focus: showRequest.focus, reposition: showRequest.reposition)
        }
    }

    func setSiteCodexModeIndicator(_ enabled: Bool) {
        siteCodexMode = enabled
        panelContent?.setCodexMode(isCodexMode || siteCodexMode)
    }

    func resetModeAfterSessionClear() {
        guard !isTerminated else { return }
        cancelResetCheck()
        mode = .chat
        codexPage = nil
        pagePresentations.removeAll()
        panelContent?.setWebView(regularPage.container)
        updatePagePresentation()
        if window.isKeyWindow {
            window.makeFirstResponder(regularPage.view)
            regularPage.focusComposer()
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        requestClose()
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        onBecomeKey?(self)
    }

    func setToast(_ toast: NSView?) {
        panelContent?.setToast(toast)
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard !window.isShowingImagePreview else { return }
        cancelWindowDrag()
        liveResizeStartSize = window.frame.size
        frameBeforeExpansion = nil
        panelContent?.setExpanded(false)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        let startingSize = liveResizeStartSize
        liveResizeStartSize = nil
        guard !window.isShowingImagePreview, let startingSize, window.frame.size != startingSize else { return }
        onRememberSize?(window.frame.size)
    }

    @objc func requestNewChat() {
        guard canChangeMode, canNavigate(), prepareNewChat(), !isCodexMode else { return }
        navigate { [regularPage] in regularPage.load(Mode.chat.homeURL) }
    }

    @objc func requestReload() {
        navigate { [page] in page.retry() }
    }

    func requestBack() {
        guard page.canGoBack else { return }
        navigate { [page] in page.goBack() }
    }

    func requestForward() {
        guard page.canGoForward else { return }
        navigate { [page] in page.goForward() }
    }

    @objc func requestToggleExpanded() {
        guard !isBusy, !window.isShowingImagePreview, let screen = window.screen else { return }
        cancelWindowDrag()
        if let frameBeforeExpansion {
            self.frameBeforeExpansion = nil
            window.setFrame(frameBeforeExpansion, display: true)
        } else {
            frameBeforeExpansion = window.frame
            window.setFrame(screen.visibleFrame, display: true)
        }
        panelContent?.setExpanded(frameBeforeExpansion != nil)
    }

    private func configureContent(moreMenu: NSMenu) {
        guard let panelActionTarget else { return }
        panelContent?.commitInstanceRename()
        notices.removeFromSuperview()
        page.container.removeFromSuperview()
        let content = CompanionPanelContent(
            webView: page.container, noticeBar: notices,
            closeTarget: self, closeAction: #selector(requestClose), minimizeAction: #selector(requestHide),
            expandTarget: self, expandAction: #selector(requestToggleExpanded),
            newChatTarget: self, newChatAction: #selector(requestNewChat),
            panelActionTarget: panelActionTarget, switchModeAction: switchModeAction,
            newInstanceAction: newInstanceAction, temporaryInstanceAction: temporaryInstanceAction,
            instanceNumber: number,
            instanceName: instanceName, onInstanceNameChange: { [weak self] name in
                self?.instanceName = name
                self?.updateWindowTitle()
            },
            moreMenu: moreMenu, controlsPlacement: controlsPlacement,
            onWindowDrag: { [weak self] event in self?.handleWindowDrag(event) }
        )
        panelContent = content
        window.contentView = content
        updateWindowTitle()
        retryButton.title = L10n.text("Повторить попытку")
        revealButton.title = L10n.text("Показать в Finder")
        dismissButton.title = L10n.text("Закрыть")
        content.setExpanded(frameBeforeExpansion != nil)
        content.setShortcutHints(close: shortcutHints.close, expand: shortcutHints.expand, newChat: shortcutHints.newChat)
        updatePagePresentation()
    }

    private func updateWindowTitle() {
        let title = instanceName.map { "\($0) #\(number)" } ?? L10n.text("Дополнительное окно %d", number)
        window.title = "Companion Chat — " + title
    }

    private func makeNoticeRow(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        return row
    }

    private func webPage(for mode: Mode) -> ChatWebView? {
        switch mode {
        case .chat: return regularPage
        case .codex: return codexPage
        }
    }

    private func connectPage(_ page: ChatWebView, for mode: Mode) {
        page.onConversationURLChange = { [weak self, weak page] _ in
            guard let self, let page, page === self.page else { return }
            panelContent?.setTemporaryChat(page.isTemporaryChat)
        }
        page.onSiteCodexModeChange = { [weak self] isCodex in
            self?.onSiteCodexModeChange?(isCodex)
        }
        page.onUnhandledEscape = { [weak self, weak page] in
            guard let self, let page, page === self.page else { return }
            requestHide()
        }
        page.onPageColorsChange = { [weak self, weak page] colors in
            guard let self, let page, page === webPage(for: mode) else { return }
            pagePresentations[mode, default: PagePresentation()].colors = colors
            if self.mode == mode { updatePagePresentation() }
        }
        page.onFailure = { [weak self, weak page] message in
            guard let self, let page, page === webPage(for: mode) else { return }
            pagePresentations[mode, default: PagePresentation()].notice = message
            if self.mode == mode { updatePagePresentation() }
        }
        page.onLoad = { [weak self, weak page] in
            guard let self, let page, page === webPage(for: mode) else { return }
            pagePresentations[mode, default: PagePresentation()].notice = nil
            guard self.mode == mode else { return }
            updatePagePresentation()
            if window.isKeyWindow, window.firstResponder === page.view {
                page.focusComposer()
            }
        }
        page.onDownloadFailure = { [weak self, weak page] message in
            guard let self, let page, page === webPage(for: mode) else { return }
            pagePresentations[mode, default: PagePresentation()].download = .failed(message)
            if self.mode == mode { updatePagePresentation() }
        }
        page.onDownloadSuccess = { [weak self, weak page] url in
            guard let self, let page, page === webPage(for: mode) else { return }
            pagePresentations[mode, default: PagePresentation()].download = .saved(url)
            if self.mode == mode { updatePagePresentation() }
        }
    }

    private func updatePagePresentation() {
        let presentation = pagePresentations[mode]
        panelContent?.setTemporaryChat(page.isTemporaryChat)
        panelContent?.setCodexMode(isCodexMode || siteCodexMode)
        panelContent?.setPageColors(
            backgroundColor: presentation?.colors?.backgroundColor,
            foregroundColor: presentation?.colors?.foregroundColor
        )
        pageNoticeLabel.stringValue = presentation?.notice ?? ""
        pageNoticeLabel.toolTip = presentation?.notice
        pageNoticeRow.isHidden = presentation?.notice == nil

        let downloadNotice = presentation?.download
        switch downloadNotice {
        case .saved(let url):
            downloadNoticeLabel.stringValue = L10n.text("Файл сохранён: %@", url.lastPathComponent)
            revealButton.isHidden = false
        case .failed(let message):
            downloadNoticeLabel.stringValue = message
            revealButton.isHidden = true
        case nil:
            downloadNoticeLabel.stringValue = ""
        }
        downloadNoticeLabel.toolTip = downloadNoticeLabel.stringValue
        downloadNoticeRow.isHidden = downloadNotice == nil
    }

    private func navigate(_ action: @escaping () -> Void) {
        guard canChangeMode, canNavigate() else { return }
        let view = page.view
        let url = view.url
        isCheckingNavigation = true
        Task { [weak self] in
            guard let self else { return }
            let hasUnsavedWork = await page.hasUnsavedWork()
            isCheckingNavigation = false
            guard isVisible, !isBusy, canNavigate(), view === page.view, url == view.url else { return }
            guard hasUnsavedWork else {
                action()
                return
            }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.text("Покинуть текущую страницу?")
            alert.informativeText = L10n.text("В текущем чате есть черновик, вложение или незавершённый ответ. При переходе они могут пропасть.")
            let stay = alert.addButton(withTitle: L10n.text("Остаться"))
            stay.keyEquivalent = "\u{1B}"
            alert.addButton(withTitle: L10n.text("Продолжить")).hasDestructiveAction = true
            alert.beginSheetModal(for: window) { response in
                guard response == .alertSecondButtonReturn, self.canNavigate(),
                      view === self.page.view, url == view.url else { return }
                action()
            }
        }
    }

    @objc private func requestHide() {
        hide { [weak self] in self?.onHide() }
    }

    @objc func requestClose() {
        guard !isBusy, !isTerminated else { return }
        if page.requestImagePreviewClose() { return }
        let preference = "suppressInstanceCloseConfirmation"
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: preference) {
            terminate()
            return
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.text("Закрыть дополнительное окно %d?", number)
        alert.informativeText = L10n.text("Черновик и состояние этого окна будут потеряны. Сохранённые диалоги останутся в истории ChatGPT.")
        let close = alert.addButton(withTitle: L10n.text("Закрыть окно"))
        close.hasDestructiveAction = true
        close.keyEquivalent = ""
        let cancel = alert.addButton(withTitle: L10n.text("Отмена"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L10n.text("Больше не спрашивать при закрытии дополнительных окон")
        alert.suppressionButton?.state = .off
        let sheet = alert.window
        let cancelKeys = ["\u{1B}", "\r", "\u{03}"]
        let cancelMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak window, weak sheet] event in
            guard let window, let sheet, event.window === sheet,
                  let key = event.charactersIgnoringModifiers, cancelKeys.contains(key) else {
                return event
            }
            window.endSheet(sheet, returnCode: .alertSecondButtonReturn)
            return nil
        }
        alert.beginSheetModal(for: window) { [weak self] response in
            if let cancelMonitor { NSEvent.removeMonitor(cancelMonitor) }
            guard let self, response == .alertFirstButtonReturn else { return }
            if alert.suppressionButton?.state == .on { defaults.set(true, forKey: preference) }
            terminate()
        }
        sheet.defaultButtonCell = cancel.cell as? NSButtonCell
        cancel.keyEquivalent = "\r"
    }

    private func terminate() {
        guard !isTerminated else { return }
        isTerminated = true
        cancelResetCheck()
        cancelWindowDrag()
        visibilityAnimation.cancel(in: window)
        window.orderOut(nil)
        onClose()
        Task { [regularPage, codexPage] in
            await regularPage.discard()
            await codexPage?.discard()
        }
    }

    @objc private func revealDownload() {
        guard case .saved(let url) = pagePresentations[mode]?.download else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func dismissDownloadNotice() {
        pagePresentations[mode]?.download = nil
        updatePagePresentation()
    }

    private func handleWindowDrag(_ event: NSEvent) {
        guard !window.isShowingImagePreview else { return }
        let pointer = NSEvent.mouseLocation
        if event.type == .leftMouseDown {
            cancelWindowDrag()
            let frame = window.frame
            let canSnap = frameBeforeExpansion == nil
            windowDrag = WindowDrag(
                frame: frame, pointer: pointer, canSnap: canSnap,
                startingScreenFrame: canSnap ? screenSnapFrame?(frame, nil) : nil,
                startingAdjacentFrame: canSnap ? adjacentFrame(for: frame) : nil
            )
            return
        }

        guard var drag = windowDrag else { return }
        let frame = event.type == .flagsChanged ? window.frame
            : drag.frame.offsetBy(dx: pointer.x - drag.pointer.x, dy: pointer.y - drag.pointer.y)
        if event.type == .leftMouseDragged {
            drag.moved = drag.moved || frame != drag.frame
        }
        if event.type == .leftMouseUp, !drag.moved {
            cancelWindowDrag()
            return
        }
        guard drag.moved else { return }
        let tracking = drag
        let target = drag.snap.target(
            for: frame, enabled: drag.canSnap && !event.modifierFlags.contains(.option),
            canRetain: { WindowPlacement.screen(containing: $0) == WindowPlacement.screen(containing: frame) },
            nearest: { snapTarget(for: frame, drag: tracking) }
        )
        if event.type == .leftMouseUp {
            cancelWindowDrag()
            let animate = target != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            window.setFrame(target ?? frame, display: true, animate: animate)
        } else {
            windowDrag = drag
            if event.type == .leftMouseDragged { window.setFrameOrigin(frame.origin) }
            snapPreview.show(target)
        }
    }

    private func adjacentFrame(for frame: NSRect, excluding excluded: NSRect? = nil) -> NSRect? {
        PanelAdjacentSnap.nearestFrame(for: frame, beside: neighboringFrames?() ?? [], excluding: excluded)
    }

    private func snapTarget(for frame: NSRect, drag: WindowDrag) -> NSRect? {
        guard drag.canSnap else { return nil }
        let screenTarget = screenSnapFrame?(frame, drag.startingScreenFrame)
        guard let adjacent = adjacentFrame(for: frame, excluding: drag.startingAdjacentFrame) else { return screenTarget }
        guard let screenTarget else { return adjacent }
        let screenDistance = hypot(screenTarget.minX - frame.minX, screenTarget.minY - frame.minY)
        let adjacentDistance = hypot(adjacent.minX - frame.minX, adjacent.minY - frame.minY)
        return adjacentDistance <= screenDistance ? adjacent : screenTarget
    }

    private func cancelWindowDrag() {
        windowDrag = nil
        snapPreview.show(nil)
    }

    private func placeWindow(nextTo primaryFrame: NSRect, size: NSSize, on screen: NSScreen) {
        let available = screen.visibleFrame
        let gap: CGFloat = 12
        let size = NSSize(width: min(size.width, available.width), height: min(size.height, available.height))
        let occupied = (neighboringFrames?() ?? []).filter { $0.intersects(available) }
        let spaceOnLeft = primaryFrame.minX - available.minX
        let spaceOnRight = available.maxX - primaryFrame.maxX
        let x = spaceOnRight >= spaceOnLeft ? primaryFrame.maxX + gap : primaryFrame.minX - gap - size.width
        let candidate = NSRect(x: x, y: primaryFrame.maxY - size.height, width: size.width, height: size.height)
        let preferred = Self.constrain(candidate, in: available)
        if occupied.allSatisfy({ !$0.intersects(preferred) }) {
            window.setFrame(preferred, display: isVisible)
            return
        }

        let nearby = ([primaryFrame] + occupied).flatMap { neighbor in
            let top = neighbor.maxY - size.height
            return [
                NSRect(origin: NSPoint(x: neighbor.minX - gap - size.width, y: top), size: size),
                NSRect(origin: NSPoint(x: neighbor.maxX + gap, y: top), size: size),
                NSRect(origin: NSPoint(x: neighbor.minX, y: neighbor.minY - gap - size.height), size: size),
                NSRect(origin: NSPoint(x: neighbor.minX, y: neighbor.maxY + gap), size: size)
            ]
        }
        let free = nearby.filter { frame in
            available.contains(frame) && occupied.allSatisfy { !$0.intersects(frame) }
        }
        if let nearest = free.min(by: { distance($0, from: preferred) < distance($1, from: preferred) }) {
            window.setFrame(nearest, display: isVisible)
            return
        }

        let cascades = (1...occupied.count).flatMap { index in
            let step = CGFloat(index) * 24
            return [preferred.offsetBy(dx: step, dy: -step), preferred.offsetBy(dx: -step, dy: step)]
                .map { Self.constrain($0, in: available) }
        }
        let distinct = cascades.first { frame in !occupied.contains(frame) }
        window.setFrame(distinct ?? preferred, display: isVisible)
    }

    private func distance(_ frame: NSRect, from reference: NSRect) -> CGFloat {
        hypot(frame.minX - reference.minX, frame.minY - reference.minY)
    }

    private static func constrain(_ frame: NSRect, in available: NSRect) -> NSRect {
        let width = min(frame.width, available.width)
        let height = min(frame.height, available.height)
        return NSRect(
            x: min(max(frame.minX, available.minX), available.maxX - width),
            y: min(max(frame.minY, available.minY), available.maxY - height),
            width: width,
            height: height
        )
    }
}
