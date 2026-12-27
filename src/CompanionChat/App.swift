import AppKit
import Carbon
import Sparkle

@main
@MainActor
final class CompanionChatApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private enum Mode: String {
        case chat, codex

        var savedPageKey: String {
            switch self {
            case .chat: return "lastChatPage"
            case .codex: return "lastCodexPage"
            }
        }

        var homeURL: URL { self == .chat ? ChatWebView.homeURL : ChatWebView.codexURL }
    }

    private enum DownloadNotice {
        case saved(URL)
        case failed(String)
    }

    private struct ComposerRequest {
        struct Destination {
            let url: URL?
            let navigationStamp: UUID
        }

        let text: String
        let sendImmediately: Bool
        var destination: Destination? = nil
        var targetPanel: ExtraChatPanel? = nil
        var showsInsertionToast = false
    }

    private enum ComposerNotice: Equatable {
        case insertionUnavailable
        case newChatUnavailable
        case sendBlocked
        case insertedWithoutSending
        case uncertainSend

        var title: String {
            switch self {
            case .insertionUnavailable: return L10n.text("Не удалось вставить текст")
            case .newChatUnavailable: return L10n.text("Не удалось открыть новый чат. Промпт можно скопировать.")
            case .sendBlocked: return L10n.text("Автоотправка недоступна. Можно вставить промпт в поле ввода.")
            case .insertedWithoutSending: return L10n.text("Промпт вставлен. Отправьте его в ChatGPT.")
            case .uncertainSend: return L10n.text("Не удалось подтвердить отправку. Проверьте чат.")
            }
        }
    }

    private struct PanelDrag {
        let frame: NSRect
        let pointer: NSPoint
        let canSnap: Bool
        let startingSnapFrame: NSRect?
        let startingAdjacentFrame: NSRect?
        var moved = false
        var snap = PanelSnapHysteresis()
    }

    private let appInstance: AppInstance
    private let defaults = UserDefaults.standard
    private var updaterController: SPUStandardUpdaterController?
    private let regularChat = ChatWebView()
    private var codexChat: ChatWebView?
    private var mode: Mode = .chat
    private var siteCodexMode = false
    private var isSwitchingSiteMode = false
    private var showsCodexMode: Bool { mode == .codex || siteCodexMode }
    private var loadedModes: Set<Mode> = []
    private var chat: ChatWebView { mode == .codex ? codexChat ?? regularChat : regularChat }
    private let panel = CompanionPanel()
    private let notice = NSTextField(labelWithString: "")
    private let downloadLabel = NSTextField(labelWithString: "")
    private var downloadBar: NSStackView?
    private var revealDownloadButton: NSButton?
    private var downloadNotices: [Mode: DownloadNotice] = [:]
    private var composerRequests: [ComposerRequest] = []
    private var composerNotice: ComposerNotice?
    private weak var composerNoticePanel: ExtraChatPanel?
    private weak var composerToastPanel: ExtraChatPanel?
    private var insertionConfirmation: (id: UUID, panel: ExtraChatPanel?)?
    private var selectedTexts: [String] = []
    private var selectionTask: Task<Void, Never>?
    private var isCheckingNavigation = false
    private var extraPanels: [ExtraChatPanel] = []
    private var focusedExtraPanel: ExtraChatPanel? { extraPanels.first(where: \.isKeyWindow) }
    private weak var lastUsedExtraPanel: ExtraChatPanel?
    private var isPreparingGroupHide = false
    private let visibilityAnimation = PanelVisibilityAnimation()
    private var noticeBar: NSView?
    private var panelContent: CompanionPanelContent?
    private var frameBeforeExpansion: NSRect?
    private var isClearingSession = false
    private var statusItem: NSStatusItem?
    private var lastActiveExternalApp: NSRunningApplication?
    private var hiddenAt: Date?
    private var isCheckingReset = false
    private var settings: SettingsWindow?
    private var rememberSizeFromInstance: Int?
    private var shortcutError: (any Error)?
    private var codexShortcutError: (any Error)?
    private var renderedLanguage = L10n.effectiveLanguage
    private var pageColorsByMode: [Mode: ChatPageColors] = [:]
    private var chatNotices: [Mode: String] = [:]
    private var shortcut = Shortcut.default
    private var codexShortcut = Shortcut.codexDefault
    private var localShortcuts: [String: Shortcut] = [:]
    private var commandItems: [String: [NSMenuItem]] = [:]
    private lazy var hotkey = GlobalShortcut { [weak self] candidate in
        guard let self, settings?.captureRegisteredShortcut(candidate) != true else { return }
        togglePanel()
    }
    private lazy var codexHotkey = GlobalShortcut { [weak self] candidate in
        guard let self, settings?.captureRegisteredShortcut(candidate) != true else { return }
        toggleCodexPanel()
    }
    private var panelShortcutMonitor: Any?
    private lazy var placement = WindowPlacement(defaults: defaults)
    private lazy var snapPreview = PanelSnapPreview(owner: panel)
    private var panelDrag: PanelDrag?
    private var isApplyingFrame = false
    private var didFinishLaunching = false
    private var pendingDeepLink: CompanionDeepLink?

    private var controlsPlacement: PanelControlsPlacement {
        defaults.string(forKey: "panelControlsPlacement").flatMap(PanelControlsPlacement.init(rawValue:)) ?? .side
    }

    private var animationSettings: PanelAnimationSettings {
        defaults.data(forKey: "panelAnimationSettings").flatMap {
            try? JSONDecoder().decode(PanelAnimationSettings.self, from: $0)
        } ?? PanelAnimationSettings()
    }

    private let commands: [(title: String, action: Selector, shortcut: Shortcut)] = [
        ("Новый чат", #selector(newChat), Shortcut(menuKey: "n", keyCode: kVK_ANSI_N)),
        (
            "New Instance", #selector(openNewInstance),
            Shortcut(menuKey: "n", keyCode: kVK_ANSI_N, modifiers: [.command, .shift])
        ),
        ("Перезагрузить страницу", #selector(retry), Shortcut(menuKey: "r", keyCode: kVK_ANSI_R)),
        ("Назад", #selector(goBack), Shortcut(menuKey: "[", keyCode: kVK_ANSI_LeftBracket)),
        ("Вперёд", #selector(goForward), Shortcut(menuKey: "]", keyCode: kVK_ANSI_RightBracket)),
        ("Развернуть / восстановить", #selector(toggleExpanded), Shortcut(menuKey: "f", keyCode: kVK_ANSI_F)),
        ("Сбросить размер", #selector(resetPanelSize), Shortcut(menuKey: "o", keyCode: kVK_ANSI_O)),
        ("Закрыть окно", #selector(closeCurrentWindow), Shortcut(menuKey: "w", keyCode: kVK_ANSI_W)),
        ("Завершить Companion Chat", #selector(quit), Shortcut(menuKey: "q", keyCode: kVK_ANSI_Q))
    ]

    private let editCommands: [(title: String, action: String, shortcut: Shortcut)] = [
        ("Отменить", "undo:", Shortcut(menuKey: "z", keyCode: kVK_ANSI_Z)),
        ("Повторить", "redo:", Shortcut(menuKey: "z", keyCode: kVK_ANSI_Z, modifiers: [.command, .shift])),
        ("Вырезать", "cut:", Shortcut(menuKey: "x", keyCode: kVK_ANSI_X)),
        ("Копировать", "copy:", Shortcut(menuKey: "c", keyCode: kVK_ANSI_C)),
        ("Вставить", "paste:", Shortcut(menuKey: "v", keyCode: kVK_ANSI_V)),
        ("Выбрать всё", "selectAll:", Shortcut(menuKey: "a", keyCode: kVK_ANSI_A))
    ]

    private init(instance: AppInstance) {
        appInstance = instance
        super.init()
    }

    static func main() {
        do {
            guard let instance = try AppInstance.acquire() else {
                AppInstance.requestExistingWindow()
                return
            }
            let application = NSApplication.shared
            let delegate = CompanionChatApp(instance: instance)
            application.delegate = delegate
            application.setActivationPolicy(.accessory)
            application.run()
            withExtendedLifetime(delegate) {}
        } catch {
            let application = NSApplication.shared
            application.setActivationPolicy(.accessory)
            let alert = NSAlert(error: error)
            alert.messageText = L10n.text("Не удалось запустить Companion Chat")
            alert.runModal()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let workspace = NSWorkspace.shared
        rememberExternalApp(workspace.frontmostApplication)
        workspace.notificationCenter.addObserver(
            self, selector: #selector(workspaceDidActivateApplication(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: workspace
        )
        AppAppearance.selected(in: defaults).apply()
        configureWindow()
        connect(regularChat, for: .chat)
        if let data = defaults.data(forKey: "localShortcuts"),
           let saved = try? JSONDecoder().decode([String: Shortcut].self, from: data) {
            let supported = Set(commands.map { NSStringFromSelector($0.action) })
            localShortcuts = saved.filter { supported.contains($0.key) }
        }
        if let data = defaults.data(forKey: "shortcut"),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data) {
            shortcut = saved
        }
        if let data = defaults.data(forKey: "codexShortcut"),
           let saved = try? JSONDecoder().decode(Shortcut.self, from: data) {
            codexShortcut = saved
        }
        if Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil {
            updaterController = SPUStandardUpdaterController(updaterDelegate: nil, userDriverDelegate: nil)
        }
        configureMenus()
        do {
            try hotkey.register(shortcut)
        } catch {
            shortcutError = error
        }
        registerCodexShortcut()
        panelShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return handlePanelShortcut(event)
        }
        appInstance.observeReopen { [weak self] in self?.show() }
        didFinishLaunching = true
        let link = pendingDeepLink
        pendingDeepLink = nil
        if let link, link != .show {
            openDeepLink(link)
        } else {
            loadModeIfNeeded()
            show()
        }
        NSApp.servicesProvider = self
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let panelShortcutMonitor { NSEvent.removeMonitor(panelShortcutMonitor) }
        hotkey.unregister()
        codexHotkey.unregister()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let link = urls.lazy.compactMap(CompanionDeepLink.init(url:)).first else { return }
        if didFinishLaunching {
            openDeepLink(link)
        } else {
            pendingDeepLink = link
        }
    }

    private func openDeepLink(_ link: CompanionDeepLink) {
        switch link {
        case .show:
            showPanel()
        case .chat:
            openChatMode()
        case .newChat:
            openConversation(ChatWebView.homeURL, startsNewChat: true)
        case .newChatWithPrompt(let text, let sendImmediately):
            openConversation(ChatWebView.homeURL, startsNewChat: true,
                             prompt: ComposerRequest(text: text, sendImmediately: sendImmediately))
        case .codex:
            openMode(.codex)
        case .conversation(let address):
            openConversation(address)
        case .prompt(let text, let sendImmediately):
            enqueueComposerText(text, sendImmediately: sendImmediately)
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        cancelPanelDrag()
        for instance in extraPanels { instance.invalidatePlacement() }
        settings?.updateDisplays(placement.displays)
        if panel.isVisible {
            if frameBeforeExpansion != nil, let screen = panel.screen ?? NSScreen.main {
                applyFrame(screen.visibleFrame)
            } else {
                applyFrame(placement.constrainVisible(panel.frame))
            }
        }
    }

    private func configureWindow() {
        panel.configureShell(delegate: self)
        panel.onDragModifiersChanged = { [weak self] event in self?.handlePanelDrag(event) }
        panel.runKeyEquivalent = { [weak self] event in
            self?.runCommand(for: event) ?? false
        }

        notice.lineBreakMode = .byTruncatingTail
        notice.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let noticeBar = NSStackView(views: [notice, button(L10n.text("Повторить попытку"), action: #selector(retry))])
        noticeBar.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        noticeBar.isHidden = true
        self.noticeBar = noticeBar
        let revealDownload = button(L10n.text("Показать в Finder"), action: #selector(revealDownload))
        downloadLabel.lineBreakMode = .byTruncatingMiddle
        downloadLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let downloads = statusBar([
            downloadLabel, revealDownload, button(L10n.text("Закрыть"), action: #selector(dismissDownload))
        ])
        self.downloadBar = downloads
        revealDownloadButton = revealDownload
        let notices = NSStackView(views: [noticeBar, downloads])
        notices.orientation = .vertical
        notices.alignment = .leading
        notices.spacing = 0
        for row in [noticeBar, downloads] {
            row.widthAnchor.constraint(equalTo: notices.widthAnchor).isActive = true
        }

        let content = CompanionPanelContent(
            webView: chat.container, noticeBar: notices,
            closeTarget: self, closeAction: #selector(requestWindowClose), minimizeAction: #selector(hide),
            expandTarget: self, expandAction: #selector(toggleExpanded),
            newChatTarget: self, newChatAction: #selector(newChat),
            panelActionTarget: self,
            switchModeAction: #selector(switchPanelMode), newInstanceAction: #selector(openNewInstance),
            temporaryInstanceAction: #selector(openTemporaryInstance(_:)),
            moreMenu: makePanelMenu(), controlsPlacement: controlsPlacement,
            onWindowDrag: { [weak self] event in self?.handlePanelDrag(event) }
        )
        panelContent = content
        panel.contentView = content
        updateModeAppearance()
        panel.cancelAction = { [weak self] in
            guard let self else { return false }
            if chat.view.url != nil, let responder = panel.firstResponder as? NSView,
               responder.isDescendant(of: chat.container) {
                return false
            }
            return hideFromEscape()
        }
    }

    private func makePanelMenu(instanceNumber: Int? = nil) -> NSMenu {
        let menu = NSMenu()
        for (title, action) in [
            ("Открыть в ChatGPT", #selector(openInNativeChatGPT(_:))),
            ("Открыть в браузере", #selector(openInBrowser(_:))),
            ("Скопировать ссылку на разговор", #selector(copyConversationLink(_:)))
        ] {
            let item = makeItem(L10n.text(title), action)
            item.representedObject = instanceNumber
            menu.addItem(item)
        }
        return menu
    }

    private func conversationPage(for item: NSMenuItem) -> ChatWebView? {
        if let instanceNumber = item.representedObject as? Int {
            return extraPanels.first(where: { $0.number == instanceNumber })?.page
        }
        return chat
    }

    private func connect(_ page: ChatWebView, for pageMode: Mode) {
        page.onSiteCodexModeChange = { [weak self] isCodex in
            self?.updateSiteMode(isCodex)
        }
        page.onConversationURLChange = { [weak self, weak page] _ in
            guard let self, let page else { return }
            if !isClearingSession, let url = page.view.url,
               let destination = ChatWebView.resumeURL(from: url, forCodex: pageMode == .codex) {
                defaults.set(destination.absoluteString, forKey: pageMode.savedPageKey)
            }
        }
        page.onPageColorsChange = { [weak self] color in
            guard let self else { return }
            pageColorsByMode[pageMode] = color
            if mode == pageMode { updateModeAppearance() }
        }
        page.onUnhandledEscape = { [weak self] in
            guard let self, mode == pageMode else { return }
            _ = hideFromEscape()
        }
        page.onFailure = { [weak self] message in
            guard let self else { return }
            chatNotices[pageMode] = message
            if mode == pageMode { updateModeAppearance() }
        }
        page.onDownloadFailure = { [weak self] message in
            self?.setDownloadNotice(.failed(message), for: pageMode)
        }
        page.onDownloadSuccess = { [weak self] file in
            self?.setDownloadNotice(.saved(file), for: pageMode)
        }
        page.onLoad = { [weak self, weak page] in
            guard let self, let page else { return }
            chatNotices[pageMode] = nil
            guard mode == pageMode else { return }
            updateModeAppearance()
            if panel.isKeyWindow, panel.firstResponder === page.view {
                page.focusComposer()
            }
        }
    }

    private func updateModeAppearance() {
        panel.title = mode == .chat ? "Companion Chat — ChatGPT" : "Companion Chat — Codex"
        updateModeButtons()
        let appearance = pageColorsByMode[mode]
        panelContent?.setPageColors(
            backgroundColor: appearance?.backgroundColor, foregroundColor: appearance?.foregroundColor
        )
        notice.stringValue = chatNotices[mode] ?? ""
        noticeBar?.isHidden = chatNotices[mode] == nil
        updateDownloadNotice()
        updateSelectionNotice()
    }

    private func selectMode(_ requestedMode: Mode) {
        guard requestedMode != mode else { return }
        if requestedMode == .codex, codexChat == nil {
            let page = ChatWebView(dataStore: regularChat.view.configuration.websiteDataStore, language: renderedLanguage)
            codexChat = page
            connect(page, for: .codex)
        }
        mode = requestedMode
        panelContent?.setWebView(chat.container)
        updateModeAppearance()
        for instance in extraPanels { instance.setCodexMode(mode == .codex) }
    }

    private func updateSiteMode(_ isCodex: Bool) {
        guard !isClearingSession, siteCodexMode != isCodex else { return }
        siteCodexMode = isCodex
        updateModeButtons()
    }

    private func updateModeButtons() {
        panelContent?.setCodexMode(showsCodexMode)
        for instance in extraPanels { instance.setSiteCodexModeIndicator(siteCodexMode) }
    }

    private func loadModeIfNeeded() {
        guard loadedModes.insert(mode).inserted else { return }
        let savedPage = defaults.string(forKey: mode.savedPageKey)
            .flatMap { URL(string: $0) }
            .flatMap { ChatWebView.resumeURL(from: $0, forCodex: mode == .codex) }
        chat.load(savedPage ?? mode.homeURL)
    }

    private func configureMenus() {
        commandItems.removeAll(keepingCapacity: true)
        let main = NSMenu()
        let app = NSMenuItem()
        let appMenu = NSMenu(title: "Companion Chat")
        appMenu.addItem(makeItem(L10n.text("О Companion Chat"), #selector(openAbout)))
        addUpdateMenu(to: appMenu)
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem(L10n.text("Настройки…"), #selector(openSettings)))
        appMenu.addItem(makeItem(L10n.text("Сочетания клавиш…"), #selector(openShortcutSettings)))
        appMenu.addItem(.separator())
        appMenu.addItem(makeItem(L10n.text("Выйти и очистить веб-сеанс…"), #selector(confirmClearSession)))
        appMenu.addItem(makeCommandItem(#selector(quit)))
        app.submenu = appMenu
        main.addItem(app)
        let chat = NSMenuItem()
        let chatMenu = NSMenu(title: L10n.text("Чат"))
        addChatItems(to: chatMenu)
        chat.submenu = chatMenu
        main.addItem(chat)
        let edit = NSMenuItem()
        let editMenu = NSMenu(title: L10n.text("Правка"))
        for command in editCommands {
            let item = NSMenuItem(title: L10n.text(command.title), action: NSSelectorFromString(command.action), keyEquivalent: "")
            apply(command.shortcut, to: item)
            editMenu.addItem(item)
        }
        edit.submenu = editMenu
        main.addItem(edit)
        NSApp.mainMenu = main

        let statusItem = statusItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menuIcon = NSImage(named: "CompanionChatMenu")
        menuIcon?.isTemplate = true
        menuIcon?.accessibilityDescription = "Companion Chat"
        statusItem.button?.image = menuIcon
            ?? NSImage(systemSymbolName: "bubble.left", accessibilityDescription: "Companion Chat")
        statusItem.button?.toolTip = "Companion Chat"
        let menu = NSMenu()
        menu.addItem(makeItem(L10n.text("Показать Companion Chat"), #selector(openChatMode)))
        menu.addItem(.separator())
        addChatItems(to: menu, includeOpenCommands: false)
        menu.addItem(.separator())
        menu.addItem(makeItem(L10n.text("Настройки…"), #selector(openSettings)))
        menu.addItem(.separator())
        menu.addItem(makeItem(L10n.text("Выйти и очистить веб-сеанс…"), #selector(confirmClearSession)))
        menu.addItem(makeCommandItem(#selector(quit)))
        statusItem.menu = menu
        self.statusItem = statusItem
        updateRailShortcutHints()
    }

    private func addUpdateMenu(to menu: NSMenu) {
        guard let updaterController else { return }
        let title = L10n.text("Обновления")
        let submenu = NSMenu(title: title)
        let check = NSMenuItem(title: L10n.text("Проверить обновления…"),
                               action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        check.target = updaterController
        submenu.addItem(check)
        submenu.addItem(.separator())
        submenu.addItem(makeItem(L10n.text("Проверять автоматически"), #selector(toggleAutomaticUpdateChecks)))
        submenu.addItem(makeItem(L10n.text("Устанавливать автоматически"), #selector(toggleAutomaticUpdates)))
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }

    @objc private func toggleAutomaticUpdateChecks() {
        guard let updater = updaterController?.updater else { return }
        updater.automaticallyChecksForUpdates.toggle()
    }

    @objc private func toggleAutomaticUpdates() {
        guard let updater = updaterController?.updater, updater.automaticallyChecksForUpdates else { return }
        updater.automaticallyDownloadsUpdates.toggle()
    }

    private func updateRailShortcutHints() {
        func hint(for action: Selector) -> String? {
            let key = NSStringFromSelector(action)
            return (localShortcuts[key] ?? commands.first { $0.action == action }?.shortcut)?.displayName
        }
        panelContent?.setShortcutHints(
            close: hint(for: #selector(closeCurrentWindow)),
            expand: hint(for: #selector(toggleExpanded)),
            newChat: hint(for: #selector(newChat))
        )
        for instance in extraPanels {
            instance.setShortcutHints(
                close: hint(for: #selector(closeCurrentWindow)),
                expand: hint(for: #selector(toggleExpanded)),
                newChat: hint(for: #selector(newChat))
            )
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if renderedLanguage != L10n.effectiveLanguage {
            retranslateInterface()
        }
        settings?.updateSelectionPermission()
    }

    private func addChatItems(to menu: NSMenu, includeOpenCommands: Bool = true) {
        menu.addItem(makeCommandItem(#selector(newChat)))
        menu.addItem(makeCommandItem(#selector(openNewInstance)))
        if includeOpenCommands {
            menu.addItem(makeItem(L10n.text("Открыть Codex"), #selector(openCodex)))
            menu.addItem(makeItem(L10n.text("Открыть ссылку…"), #selector(openChatLink)))
            menu.addItem(makeItem(L10n.text("Открыть в браузере"), #selector(openInBrowser(_:))))
        }
        menu.addItem(makeCommandItem(#selector(retry)))
        menu.addItem(.separator())
        menu.addItem(makeCommandItem(#selector(goBack)))
        menu.addItem(makeCommandItem(#selector(goForward)))
        menu.addItem(.separator())
        menu.addItem(makeCommandItem(#selector(toggleExpanded)))
        menu.addItem(makeCommandItem(#selector(resetPanelSize)))
        menu.addItem(makeCommandItem(#selector(closeCurrentWindow)))
    }

    private func makeItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func makeCommandItem(_ action: Selector) -> NSMenuItem {
        let command = commands.first { $0.action == action }!
        let key = NSStringFromSelector(action)
        let item = makeItem(L10n.text(command.title), action)
        commandItems[key, default: []].append(item)
        apply(localShortcuts[key] ?? command.shortcut, to: item)
        return item
    }

    private func apply(_ shortcut: Shortcut, to item: NSMenuItem) {
        item.keyEquivalent = shortcut.menuKeyEquivalent ?? ""
        item.keyEquivalentModifierMask = shortcut.menuModifiers
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let extraPanel = focusedExtraPanel {
            switch item.action {
            case #selector(newChat), #selector(retry), #selector(toggleExpanded), #selector(resetPanelSize),
                 #selector(closeCurrentWindow):
                return !isClearingSession && !extraPanel.isBusy
            case #selector(goBack):
                return !isClearingSession && !extraPanel.isBusy && extraPanel.page.canGoBack
            case #selector(goForward):
                return !isClearingSession && !extraPanel.isBusy && extraPanel.page.canGoForward
            default: break
            }
        }
        switch item.action {
        case #selector(toggleAutomaticUpdateChecks):
            guard let updater = updaterController?.updater else { return false }
            item.state = updater.automaticallyChecksForUpdates ? .on : .off
            return true
        case #selector(toggleAutomaticUpdates):
            guard let updater = updaterController?.updater else { return false }
            item.state = updater.automaticallyDownloadsUpdates ? .on : .off
            return updater.automaticallyChecksForUpdates && updater.allowsAutomaticUpdates
        case #selector(openInBrowser(_:)), #selector(copyConversationLink(_:)):
            return !isClearingSession && conversationPage(for: item)?.conversationURL != nil
        case #selector(openInNativeChatGPT(_:)):
            return !isClearingSession && conversationPage(for: item)?.conversationURL != nil &&
                NativeChatGPT.installedApplication() != nil
        case #selector(openNewInstance):
            return canOpenNewInstance(from: focusedExtraPanel)
        case #selector(openChatMode):
            item.state = showsCodexMode ? .off : .on
            return canChangeMode
        case #selector(openCodex):
            item.state = showsCodexMode ? .on : .off
            return canChangeMode
        case #selector(newChat), #selector(openChatLink), #selector(retry), #selector(confirmClearSession):
            return !isClearingSession && panel.attachedSheet == nil
        case #selector(goBack): return !isClearingSession && panel.attachedSheet == nil && chat.canGoBack
        case #selector(goForward): return !isClearingSession && panel.attachedSheet == nil && chat.canGoForward
        case #selector(toggleExpanded), #selector(resetPanelSize): return panel.isVisible && panel.attachedSheet == nil
        case #selector(closeCurrentWindow):
            return (panel.isVisible && panel.attachedSheet == nil) || settings?.window?.isVisible == true
        default: return true
        }
    }

    private func runCommand(for event: NSEvent) -> Bool {
        if let extraPanel = focusedExtraPanel {
            guard !extraPanel.isBusy else { return false }
        } else {
            guard panel.isKeyWindow, panel.attachedSheet == nil else { return false }
        }
        for command in commands {
            let key = NSStringFromSelector(command.action)
            let shortcut = localShortcuts[key] ?? command.shortcut
            if shortcut.matches(event) {
                if event.isARepeat { return true }
                if let item = commandItems[key]?.first, !validateMenuItem(item) { return true }
                return NSApp.sendAction(command.action, to: self, from: panel)
            }
        }
        return false
    }

    private func handlePanelShortcut(_ event: NSEvent) -> NSEvent? {
        let inPrimary = event.window === panel && panel.attachedSheet == nil && !chat.isChoosingAttachment
        let extra = focusedExtraPanel
        let inExtra = extra?.isBusy == false
        guard inPrimary || inExtra else { return event }

        let modifiers = event.modifierFlags.intersection([.control, .shift, .option, .command, .function])
        if event.keyCode == UInt16(kVK_ANSI_D), modifiers == [.control, .shift], !isClearingSession,
           let page = inExtra ? extra?.page : (showsCodexMode ? nil : chat), page.canStartDictation {
            // Consume the hardware event before WebKit can also handle its shortcut.
            if !event.isARepeat { page.startDictation() }
            return nil
        }

        let handled = hotkey.handleLocalKey(event, shortcut: shortcut) ||
            codexHotkey.handleLocalKey(event, shortcut: codexShortcut)
        return handled ? nil : event
    }

    private func button(_ title: String, action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    private func statusBar(_ views: [NSView]) -> NSStackView {
        let bar = NSStackView(views: views)
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        return bar
    }

    private func setDownloadNotice(_ state: DownloadNotice, for mode: Mode) {
        downloadNotices[mode] = state
        if self.mode == mode { updateDownloadNotice() }
    }

    private func updateDownloadNotice() {
        let state = downloadNotices[mode]
        downloadBar?.isHidden = state == nil
        switch state {
        case .saved(let file):
            downloadLabel.stringValue = L10n.text("Файл сохранён: %@", file.lastPathComponent)
            revealDownloadButton?.isHidden = false
        case .failed(let reason):
            downloadLabel.stringValue = reason
            revealDownloadButton?.isHidden = true
        case nil:
            downloadLabel.stringValue = ""
        }
        downloadLabel.toolTip = downloadLabel.stringValue
    }

    @objc private func revealDownload() {
        guard case .saved(let file) = downloadNotices[mode] else { return }
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }

    @objc private func dismissDownload() {
        downloadNotices[mode] = nil
        updateDownloadNotice()
    }

    @objc(askAboutSelection:userData:error:)
    private func askAboutSelection(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) {
        guard let selection = pasteboard.string(forType: .string),
              !selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error?.pointee = L10n.text("Выделите текст и попробуйте снова.") as NSString
            return
        }
        guard !isClearingSession else {
            error?.pointee = L10n.text("Веб-сеанс уже очищается.") as NSString
            return
        }
        enqueueComposerText(selection, showsInsertionToast: true)
    }

    private func enqueueComposerText(
        _ text: String, sendImmediately: Bool = false, focus: Bool = true,
        destination: ComposerRequest.Destination? = nil, targetPanel: ExtraChatPanel? = nil,
        showsInsertionToast: Bool = false
    ) {
        guard !isClearingSession else { return }
        insertionConfirmation = nil
        composerRequests.append(ComposerRequest(
            text: text, sendImmediately: sendImmediately, destination: destination,
            targetPanel: targetPanel, showsInsertionToast: showsInsertionToast
        ))
        if focus, panel.attachedSheet == nil, !chat.isChoosingAttachment, !isCheckingNavigation {
            openMode(.chat)
        }
        guard selectionTask == nil else { return }
        selectionTask = Task { [weak self] in
            guard let self else { return }
            defer {
                selectionTask = nil
                updateSelectionNotice()
            }
            while !Task.isCancelled, let request = composerRequests.first {
                await deliverComposerRequest(request)
                guard !Task.isCancelled else { return }
                composerRequests.removeFirst()
                if !composerRequests.isEmpty { updateSelectionNotice() }
            }
        }
        updateSelectionNotice()
    }

    private func deliverComposerRequest(_ request: ComposerRequest) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !Task.isCancelled, ContinuousClock.now < deadline {
            if let destination = request.destination,
               destination.navigationStamp != regularChat.navigationStamp || destination.url != regularChat.view.url {
                retainComposerText(request.text, notice: .newChatUnavailable)
                return
            }
            if let target = request.targetPanel {
                guard extraPanels.contains(where: { $0 === target }) else { break }
                if mode == .chat, !showsCodexMode, target.isVisible, !target.isConcealing, target.canChangeMode,
                   await target.regularPage.insertSelection(request.text) {
                    confirmSelectionInsertion(request)
                    return
                }
            } else if mode == .chat, panel.isVisible, !visibilityAnimation.isConcealing,
                      panel.attachedSheet == nil, !isCheckingNavigation {
                if request.sendImmediately {
                    let result = panel.isKeyWindow ? await regularChat.submitExternalPrompt(request.text) : .notReady
                    guard !Task.isCancelled else { return }
                    switch result {
                    case .sent:
                        return
                    case .blocked:
                        retainComposerText(request.text, notice: .sendBlocked)
                        return
                    case .insertedWithoutSending:
                        composerNotice = .insertedWithoutSending
                        composerNoticePanel = nil
                        return
                    case .uncertain:
                        retainComposerText(request.text, notice: .uncertainSend)
                        return
                    case .notReady:
                        break
                    }
                } else if await regularChat.insertSelection(request.text) {
                    confirmSelectionInsertion(request)
                    return
                }
            }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        }
        if !Task.isCancelled {
            retainComposerText(
                request.text, notice: request.sendImmediately ? .sendBlocked : .insertionUnavailable,
                targetPanel: request.targetPanel
            )
        }
    }

    private func retainComposerText(
        _ text: String, notice: ComposerNotice, targetPanel: ExtraChatPanel? = nil
    ) {
        insertionConfirmation = nil
        selectedTexts.append(text)
        composerNotice = notice
        composerNoticePanel = targetPanel
    }

    private func updateSelectionNotice() {
        composerToastPanel?.setToast(nil)
        composerToastPanel = nil
        panelContent?.setToast(nil)
        guard mode == .chat else { return }
        if let request = composerRequests.first {
            if request.showsInsertionToast {
                showSelectionToast(
                    PanelToast(title: L10n.text("Вставляю выделенный текст…")), in: request.targetPanel
                )
            }
            return
        }
        if let confirmation = insertionConfirmation {
            showSelectionToast(
                PanelToast(title: L10n.text("Выделенный текст вставлен"), severity: .success), in: confirmation.panel
            )
            return
        }
        guard let composerNotice, selectionTask == nil else { return }

        var actions: [NSButton] = []
        if !selectedTexts.isEmpty {
            if composerNotice == .sendBlocked {
                actions.append(button(L10n.text("Вставить"), action: #selector(insertRetainedText)))
            }
            actions.append(button(L10n.text("Скопировать"), action: #selector(copySelection)))
        }
        let toast = PanelToast(
            title: composerNotice.title, severity: composerNotice == .insertedWithoutSending ? .info : .warning,
            actions: actions, dismiss: button(L10n.text("Закрыть"), action: #selector(dismissSelection))
        )
        showSelectionToast(toast, in: composerNoticePanel)
    }

    private func showSelectionToast(_ toast: PanelToast, in panel: ExtraChatPanel?) {
        if let target = panel, extraPanels.contains(where: { $0 === target }) {
            target.setToast(toast)
            composerToastPanel = target
        } else {
            panelContent?.setToast(toast)
        }
    }

    private func confirmSelectionInsertion(_ request: ComposerRequest) {
        guard request.showsInsertionToast, !Task.isCancelled else { return }
        let id = UUID()
        insertionConfirmation = (id, request.targetPanel)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard let self, insertionConfirmation?.id == id else { return }
            insertionConfirmation = nil
            updateSelectionNotice()
        }
    }

    @objc private func insertRetainedText() {
        guard !selectedTexts.isEmpty else { return }
        let text = selectedTexts.joined(separator: "\n\n")
        dismissSelection()
        enqueueComposerText(text)
    }

    @objc private func copySelection() {
        writeToPasteboard(selectedTexts.joined(separator: "\n\n"))
        dismissSelection()
    }

    @objc private func dismissSelection() {
        selectedTexts.removeAll()
        composerNotice = nil
        composerNoticePanel = nil
        insertionConfirmation = nil
        updateSelectionNotice()
    }

    private func writeToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private var canHideFromShortcut: Bool {
        NSApp.isActive && panel.isKeyWindow && panel.isVisible && !visibilityAnimation.isConcealing
    }

    private func frontmostSelectedText() -> String? {
        guard defaults.bool(forKey: SelectionShortcut.enabledKey),
              !isClearingSession, !isCheckingNavigation, panel.attachedSheet == nil, !chat.isChoosingAttachment,
              let source = NSWorkspace.shared.frontmostApplication,
              source.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return SelectionShortcut.selectedText(in: source)
    }

    private func togglePanel() {
        if !extraPanels.isEmpty {
            guard !isClearingSession else { return }
            if panel.attachedSheet != nil || chat.isChoosingAttachment {
                showExtraPanels()
                showPanel(focusChat: false)
                return
            }
            if let busyPanel = extraPanels.first(where: \.isBusy) {
                showPanel(focusChat: false)
                showExtraPanels(focusing: busyPanel)
                return
            }
            if (canHideFromShortcut || (NSApp.isActive && focusedExtraPanel != nil)),
                      panel.isVisible, !visibilityAnimation.isConcealing,
                      extraPanels.allSatisfy({ $0.isVisible && !$0.isConcealing }) {
                if focusedExtraPanel != nil {
                    // The primary panel restores the external app's focus after hiding the group.
                    isPreparingGroupHide = true
                    panel.makeKeyAndOrderFront(nil)
                    isPreparingGroupHide = false
                }
                for instance in extraPanels { instance.hide() }
                hide()
            } else {
                show(includeExtra: true, fromShortcut: true)
            }
            return
        }
        if mode != .chat {
            let selection = canChangeMode ? frontmostSelectedText() : nil
            openMode(.chat, fromShortcut: true)
            if let selection, !showsCodexMode {
                enqueueComposerText(selection, focus: false, showsInsertionToast: true)
            }
        } else if canHideFromShortcut {
            hide()
        } else {
            show(includeExtra: false, fromShortcut: true)
        }
    }

    private func toggleCodexPanel() {
        guard !isClearingSession else { return }
        if NSApp.isActive, let instance = focusedExtraPanel {
            guard instance.canChangeMode else { return }
            if mode == .codex, !instance.isConcealing {
                instance.hide { [weak self] in self?.focusAfterClosingExtra() }
            } else {
                guard changeMode(to: .codex) else { return }
                if instance.isConcealing { showExtraPanel(instance, focus: true) }
            }
            return
        }
        if mode == .codex, canHideFromShortcut, panel.attachedSheet == nil, !chat.isChoosingAttachment {
            hide()
        } else {
            openMode(.codex, fromShortcut: true)
        }
    }

    @objc private func show() {
        show(includeExtra: false)
    }

    private func show(includeExtra: Bool, fromShortcut: Bool = false) {
        let minutes = defaults.integer(forKey: "resetMinutes")
        guard !isCheckingReset else { return }
        let cursor = NSEvent.mouseLocation
        let selection = fromShortcut && !showsCodexMode ? frontmostSelectedText() : nil
        let targetPanel = selection != nil && includeExtra ? lastUsedExtraPanel : nil
        guard !panel.isVisible, minutes > 0, let hiddenAt,
              Date().timeIntervalSince(hiddenAt) >= TimeInterval(minutes * 60) else {
            revealPanels(cursor: cursor, includeExtra: includeExtra, selection: selection, targetPanel: targetPanel)
            return
        }
        isCheckingReset = true
        let page = chat
        Task { [weak self] in
            guard let self else { return }
            let shouldReset = await page.canReset()
            isCheckingReset = false
            guard page === chat, !panel.isVisible, !isClearingSession else { return }
            if shouldReset { page.load(mode.homeURL) }
            revealPanels(cursor: cursor, includeExtra: includeExtra, selection: selection, targetPanel: targetPanel)
        }
    }

    private func revealPanels(
        cursor: NSPoint, includeExtra: Bool, selection: String?, targetPanel: ExtraChatPanel?
    ) {
        let selection = showsCodexMode ? nil : selection
        let target = selection != nil ? targetPanel : nil
        showPanel(focusChat: target == nil, cursor: cursor)
        if includeExtra { showExtraPanels(focusing: target) }
        if let selection {
            enqueueComposerText(selection, focus: false, targetPanel: target, showsInsertionToast: true)
        }
    }

    private func showExtraPanels(focusing focused: ExtraChatPanel? = nil) {
        for instance in extraPanels where instance !== focused {
            showExtraPanel(instance, focus: false)
        }
        if let focused { showExtraPanel(focused, focus: true) }
    }

    private func showExtraPanel(_ instance: ExtraChatPanel, focus: Bool) {
        let reposition = !placement.settings.rememberPosition && !instance.isVisible
        instance.show(nextTo: frameBeforeExpansion ?? panel.chatFrame, focus: focus, reposition: reposition)
    }

    private func canOpenNewInstance(from source: ExtraChatPanel?) -> Bool {
        guard !isClearingSession else { return false }
        if let source { return !source.isBusy }
        return panel.attachedSheet == nil && !chat.isChoosingAttachment
    }

    @objc private func openNewInstance() {
        createInstance(temporary: false, source: focusedExtraPanel)
    }

    @objc private func openTemporaryInstance(_ sender: NSButton) {
        // A secondary click can leave a different panel key.
        createInstance(temporary: true, source: sender.window?.delegate as? ExtraChatPanel)
    }

    private func createInstance(temporary: Bool, source: ExtraChatPanel?) {
        guard canOpenNewInstance(from: source) else { return }
        if temporary, mode == .codex, !changeMode(to: .chat) { return }
        if source == nil, !panel.isVisible || !NSApp.isActive { showPanel(focusChat: false) }
        let parentFrame = source?.normalFrame ?? frameBeforeExpansion ?? panel.chatFrame
        let number = (extraPanels.map(\.number).max() ?? 0) + 1
        let extra = ExtraChatPanel(
            number: number,
            temporary: temporary,
            dataStore: regularChat.view.configuration.websiteDataStore,
            language: renderedLanguage,
            controlsPlacement: controlsPlacement,
            panelActionTarget: self,
            switchModeAction: #selector(switchPanelMode),
            newInstanceAction: #selector(openNewInstance),
            temporaryInstanceAction: #selector(openTemporaryInstance(_:)),
            moreMenu: makePanelMenu(instanceNumber: number),
            onClose: { [weak self] in
                guard let self else { return }
                if lastUsedExtraPanel?.number == number { lastUsedExtraPanel = nil }
                extraPanels.removeAll { $0.number == number }
                if composerNoticePanel?.number == number {
                    composerNoticePanel = nil
                    updateSelectionNotice()
                }
                if insertionConfirmation?.panel?.number == number {
                    insertionConfirmation = nil
                    updateSelectionNotice()
                }
                if NSApp.isActive, NSApp.keyWindow == nil { focusAfterClosingExtra() }
            },
            onHide: { [weak self] in self?.focusAfterClosingExtra() }
        )
        extra.runKeyEquivalent = { [weak self] event in self?.runCommand(for: event) ?? false }
        extra.onBecomeKey = { [weak self] focused in
            guard let self, !isPreparingGroupHide, !focused.isConcealing else { return }
            lastUsedExtraPanel = focused
        }
        extra.neighboringFrames = { [weak self] in
            guard let self else { return [] }
            var frames = extraPanels.filter { $0.number != number && $0.isVisible && !$0.isConcealing }.map(\.frame)
            if panel.isVisible, !visibilityAnimation.isConcealing { frames.insert(panel.frame, at: 0) }
            return frames
        }
        extra.screenSnapFrame = { [weak self] frame, excluded in
            self?.placement.snapFrame(for: frame, excluding: excluded)
        }
        extra.animationSettings = { [weak self] in self?.animationSettings ?? PanelAnimationSettings() }
        extra.canNavigate = { [weak self] in self?.isClearingSession == false }
        extra.prepareNewChat = { [weak self] in self?.changeMode(to: .chat) == true }
        extra.onSiteCodexModeChange = { [weak self] isCodex in self?.updateSiteMode(isCodex) }
        extra.resetMinutes = { [weak self] in self?.defaults.integer(forKey: "resetMinutes") ?? 0 }
        extra.onRememberSize = { [weak self] size in
            guard let self, placement.settings.rememberSize else { return }
            storePanelSize(size, fromInstance: number)
        }
        extraPanels.append(extra)
        extra.setCodexMode(mode == .codex)
        extra.setSiteCodexModeIndicator(siteCodexMode)
        updateRailShortcutHints()
        extra.show(nextTo: parentFrame, focus: true, reposition: true)
    }

    private func focusAfterClosingExtra() {
        if panel.isVisible, !visibilityAnimation.isConcealing {
            showPanel()
        } else if let other = extraPanels.reversed().first(where: { $0.isVisible && !$0.isConcealing }) {
            showExtraPanel(other, focus: true)
        } else if let app = lastActiveExternalApp, !app.isTerminated {
            if #available(macOS 14, *) { NSApp.yieldActivation(to: app) }
            app.activate(options: [])
        }
    }

    @objc private func workspaceDidActivateApplication(_ notification: Notification) {
        rememberExternalApp(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
    }

    private func rememberExternalApp(_ application: NSRunningApplication?) {
        guard let application, application.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        lastActiveExternalApp = application
    }

    private func showPanel(focusChat: Bool = true, cursor: NSPoint = NSEvent.mouseLocation) {
        hiddenAt = nil
        if !panel.isVisible {
            applyFrame(placement.frameForShowing(cursor: cursor, fallback: panel.frame))
        }
        activate()
        if chat.focusOpenFilePanel() { return }
        if let sheet = panel.attachedSheet {
            sheet.makeKeyAndOrderFront(nil)
            return
        }
        visibilityAnimation.reveal(panel, settings: animationSettings)
        panel.makeKeyAndOrderFront(nil)
        chat.refreshPageLanguage()
        settings?.setCanRememberCurrentSize(true)
        if focusChat {
            panel.makeFirstResponder(chat.view)
            chat.focusComposer()
        }
    }

    @objc private func hide() {
        guard panel.isVisible, !visibilityAnimation.isConcealing, !chat.focusOpenFilePanel() else { return }
        cancelPanelDrag()
        let hadFocus = panel.isKeyWindow
        visibilityAnimation.conceal(panel, settings: animationSettings) { [weak self] in
            guard let self else { return }
            let appToRestore = hadFocus && panel.isKeyWindow && NSApp.isActive ? lastActiveExternalApp : nil
            hiddenAt = Date()
            panel.orderOut(nil)
            settings?.setCanRememberCurrentSize(extraPanels.contains(where: \.isVisible))
            finishExpansion()
            if let appToRestore, !appToRestore.isTerminated, !appToRestore.isActive {
                if #available(macOS 14, *) {
                    NSApp.yieldActivation(to: appToRestore)
                }
                appToRestore.activate(options: [])
            }
        }
    }

    @objc private func closeCurrentWindow() {
        if let window = settings?.window, NSApp.keyWindow === window {
            settings?.close()
        } else if let extraPanel = focusedExtraPanel {
            extraPanel.requestClose()
        } else if panel.attachedSheet == nil {
            hide()
        }
    }

    private func hideFromEscape() -> Bool {
        guard panel.isKeyWindow, panel.isVisible, panel.attachedSheet == nil else { return false }
        hide()
        return true
    }

    private func activate() {
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        requestWindowClose()
        return false
    }

    @objc private func requestWindowClose() {
        if !chat.requestImagePreviewClose() { hide() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if !isPreparingGroupHide, !visibilityAnimation.isConcealing { lastUsedExtraPanel = nil }
    }

    func windowDidMove(_ notification: Notification) {
        if panel.isVisible, !panel.isShowingImagePreview, !isApplyingFrame, panelDrag == nil, frameBeforeExpansion == nil {
            placement.didMove(to: panel.frame)
        }
    }

    func windowDidResize(_ notification: Notification) {
        if panel.isVisible, !panel.isShowingImagePreview, !isApplyingFrame, frameBeforeExpansion == nil {
            if placement.didResize(to: panel.frame) {
                settings?.updatePlacement(placement.settings)
                for instance in extraPanels {
                    instance.applyConfiguredSize(placement.settings.size, preservingExpansion: true)
                }
            }
        }
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard !panel.isShowingImagePreview else { return }
        cancelPanelDrag()
        if !isApplyingFrame { finishExpansion() }
    }

    private func handlePanelDrag(_ event: NSEvent) {
        guard !panel.isShowingImagePreview else { return }
        let pointer = NSEvent.mouseLocation
        if event.type == .leftMouseDown {
            cancelPanelDrag()
            let frame = panel.frame
            let canSnap = frameBeforeExpansion == nil
            panelDrag = PanelDrag(frame: frame, pointer: pointer, canSnap: canSnap,
                                  startingSnapFrame: canSnap ? placement.snapFrame(for: frame) : nil,
                                  startingAdjacentFrame: canSnap ? adjacentFrame(for: frame) : nil)
            return
        }

        guard var drag = panelDrag else { return }
        let frame = event.type == .flagsChanged ? panel.frame
            : drag.frame.offsetBy(dx: pointer.x - drag.pointer.x, dy: pointer.y - drag.pointer.y)
        if event.type == .leftMouseDragged {
            drag.moved = drag.moved || frame != drag.frame
        }
        if event.type == .leftMouseUp, !drag.moved {
            cancelPanelDrag()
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
            cancelPanelDrag()
            let animateSnap = target != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            applyFrame(target ?? frame, animated: animateSnap)
            if frameBeforeExpansion == nil { placement.didMove(to: panel.frame) }
        } else {
            panelDrag = drag
            if event.type == .leftMouseDragged { panel.setFrameOrigin(frame.origin) }
            snapPreview.show(target)
        }
    }

    private func adjacentFrame(for frame: NSRect, excluding excluded: NSRect? = nil) -> NSRect? {
        let neighbors = extraPanels.filter { $0.isVisible && !$0.isConcealing }.map(\.frame)
        return PanelAdjacentSnap.nearestFrame(for: frame, beside: neighbors, excluding: excluded)
    }

    private func snapTarget(for frame: NSRect, drag: PanelDrag) -> NSRect? {
        guard drag.canSnap else { return nil }
        let screenTarget = placement.snapFrame(for: frame, excluding: drag.startingSnapFrame)
        guard let adjacent = adjacentFrame(for: frame, excluding: drag.startingAdjacentFrame) else { return screenTarget }
        guard let screenTarget else { return adjacent }
        let screenDistance = hypot(screenTarget.minX - frame.minX, screenTarget.minY - frame.minY)
        let adjacentDistance = hypot(adjacent.minX - frame.minX, adjacent.minY - frame.minY)
        return adjacentDistance <= screenDistance ? adjacent : screenTarget
    }

    private func cancelPanelDrag() {
        panelDrag = nil
        snapPreview.show(nil)
    }

    private func finishExpansion() {
        frameBeforeExpansion = nil
        panelContent?.setExpanded(false)
    }

    @objc private func toggleExpanded() {
        if let extraPanel = focusedExtraPanel {
            extraPanel.requestToggleExpanded()
            return
        }
        guard panel.isVisible, !panel.isShowingImagePreview, panel.attachedSheet == nil else { return }
        cancelPanelDrag()
        if let frame = frameBeforeExpansion {
            applyFrame(placement.constrainVisible(frame))
            finishExpansion()
        } else if let screen = panel.screen ?? NSScreen.main {
            frameBeforeExpansion = panel.frame
            applyFrame(screen.visibleFrame)
            panelContent?.setExpanded(true)
        }
    }

    @objc private func resetPanelSize() {
        let focused = focusedExtraPanel
        guard panel.isVisible || focused?.isVisible == true,
              panel.attachedSheet == nil, focused?.isBusy != true else { return }
        placement.settings.size = WindowPlacement.defaultSize
        settings?.updatePlacement(placement.settings)
        if panel.isVisible { resizePanel(to: WindowPlacement.defaultSize, preservingExpansion: focused != nil) }
        for instance in extraPanels {
            instance.applyConfiguredSize(WindowPlacement.defaultSize, preservingExpansion: instance !== focused)
        }
    }

    private func resizePanel(to size: NSSize, preservingExpansion: Bool = false) {
        guard !panel.isShowingImagePreview else { return }
        let previous = frameBeforeExpansion ?? panel.frame
        let resized = placement.frameForResizing(previous, to: size)
        if preservingExpansion, frameBeforeExpansion != nil {
            frameBeforeExpansion = resized
            return
        }
        finishExpansion()
        applyFrame(resized)
        placement.didMove(to: resized)
    }

    private func updateWindowPlacement(_ updated: WindowPlacementSettings) {
        let previous = placement.settings
        placement.settings = updated
        if updated.size != previous.size {
            if panel.isVisible { resizePanel(to: updated.size) }
            for instance in extraPanels { instance.applyConfiguredSize(updated.size) }
        }
        if updated.screen != previous.screen || updated.anchor != previous.anchor ||
            updated.horizontalInset != previous.horizontalInset || updated.verticalInset != previous.verticalInset ||
            updated.rememberPosition != previous.rememberPosition {
            for instance in extraPanels { instance.invalidatePlacement() }
        }
    }

    private func rememberCurrentPanelSize() {
        let remembered = extraPanels.first { $0.number == rememberSizeFromInstance && $0.isVisible }
        let source = remembered ?? (panel.isVisible ? nil : extraPanels.first(where: \.isVisible))
        if let source {
            storePanelSize(source.frame.size, fromInstance: source.number)
        } else if panel.isVisible {
            storePanelSize(panel.frame.size)
        }
    }

    private func storePanelSize(_ size: NSSize, fromInstance: Int? = nil) {
        let minimum = WindowPlacement.minimumSize
        let savedSize = NSSize(
            width: max(size.width.rounded(), minimum.width),
            height: max(size.height.rounded(), minimum.height)
        )
        placement.settings.size = savedSize
        settings?.updatePlacement(placement.settings)
        if fromInstance != nil, panel.isVisible { resizePanel(to: savedSize, preservingExpansion: true) }
        for instance in extraPanels where instance.number != fromInstance {
            instance.applyConfiguredSize(savedSize, preservingExpansion: true)
        }
    }

    @objc private func goBack() {
        if let extraPanel = focusedExtraPanel {
            extraPanel.requestBack()
            return
        }
        guard chat.canGoBack, !isClearingSession, panel.attachedSheet == nil else { return }
        navigatePreservingDraft(in: chat) { self.chat.goBack() }
    }

    @objc private func goForward() {
        if let extraPanel = focusedExtraPanel {
            extraPanel.requestForward()
            return
        }
        guard chat.canGoForward, !isClearingSession, panel.attachedSheet == nil else { return }
        navigatePreservingDraft(in: chat) { self.chat.goForward() }
    }

    private func applyFrame(_ frame: NSRect, animated: Bool = false) {
        guard frame != panel.frame else { return }
        isApplyingFrame = true
        defer { isApplyingFrame = false }
        panel.setFrame(frame, display: panel.isVisible, animate: animated)
    }

    @objc private func retry() {
        if let extraPanel = focusedExtraPanel {
            extraPanel.requestReload()
            return
        }
        navigatePreservingDraft(in: chat) {
            self.chatNotices[self.mode] = nil
            self.updateModeAppearance()
            self.chat.retry()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func newChat() {
        if let extraPanel = focusedExtraPanel {
            extraPanel.requestNewChat()
            return
        }
        openConversation(ChatWebView.homeURL, startsNewChat: true)
    }

    private func openConversation(_ address: URL, startsNewChat: Bool = false, prompt: ComposerRequest? = nil) {
        guard !isClearingSession, panel.attachedSheet == nil, !chat.isChoosingAttachment else { return }
        if !startsNewChat, regularChat.conversationURL == address {
            openMode(.chat)
            return
        }
        navigatePreservingDraft(in: regularChat, targetMode: .chat) {
            self.loadedModes.insert(.chat)
            if let prompt {
                self.regularChat.load(address) { [weak self] loaded in
                    guard let self, !isClearingSession else { return }
                    if loaded {
                        let destination = ComposerRequest.Destination(
                            url: regularChat.view.url, navigationStamp: regularChat.navigationStamp
                        )
                        enqueueComposerText(prompt.text, sendImmediately: prompt.sendImmediately,
                                            focus: false, destination: destination)
                    } else {
                        retainComposerText(prompt.text, notice: .newChatUnavailable)
                        updateSelectionNotice()
                    }
                }
            } else {
                self.regularChat.load(address)
            }
        }
    }

    private func navigatePreservingDraft(
        in page: ChatWebView, targetMode: Mode? = nil, perform: @escaping @MainActor () -> Void
    ) {
        guard !isClearingSession, !isCheckingNavigation, panel.attachedSheet == nil,
              !chat.isChoosingAttachment, !page.isChoosingAttachment else { return }
        let currentMode = mode
        let originalView = page.view
        let originalURL = page.view.url
        isCheckingNavigation = true
        Task { [weak self] in
            guard let self else { return }
            let hasDraft = await page.hasUnsavedWork()
            isCheckingNavigation = false
            guard mode == currentMode, !isClearingSession, panel.attachedSheet == nil, !chat.isChoosingAttachment,
                  !page.isChoosingAttachment, page.view === originalView, page.view.url == originalURL else { return }
            if let targetMode, !changeMode(to: targetMode, load: false) { return }
            if !hasDraft {
                perform()
                showPanel()
                return
            }
            showPanel(focusChat: false)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.text("Покинуть текущую страницу?")
            alert.informativeText = L10n.text("В текущем чате есть черновик, вложение или незавершённый ответ. При переходе они могут пропасть.")
            alert.addButton(withTitle: L10n.text("Остаться")).keyEquivalent = "\u{1B}"
            alert.addButton(withTitle: L10n.text("Продолжить")).hasDestructiveAction = true
            alert.beginSheetModal(for: panel) { [weak self] response in
                guard let self, !isClearingSession, page === chat, page.view === originalView,
                      page.view.url == originalURL else { return }
                if response == .alertSecondButtonReturn { perform() }
                showPanel()
            }
        }
    }

    @objc private func openChatMode() {
        openMode(.chat)
    }

    @objc private func openCodex() {
        if focusedExtraPanel != nil {
            _ = changeMode(to: .codex)
            return
        }
        openMode(.codex)
    }

    @objc private func switchPanelMode() {
        guard canChangeMode else { return }
        let focused = focusedExtraPanel
        let page = focused?.page ?? chat
        let requestedMode: Mode = showsCodexMode ? .chat : .codex
        if mode == .codex {
            guard changeMode(to: .chat) else { return }
            let chatPage = focused?.page ?? chat
            Task { _ = await chatPage.setSiteCodexMode(false) }
            if focused == nil { showPanel() }
            return
        }
        isSwitchingSiteMode = true
        Task { [weak self] in
            let switched = await page.setSiteCodexMode(requestedMode == .codex)
            guard let self else { return }
            isSwitchingSiteMode = false
            guard !isClearingSession else { return }
            if switched {
                updateSiteMode(requestedMode == .codex)
            } else if changeMode(to: requestedMode), focused == nil {
                showPanel()
            }
        }
    }

    private var canChangeMode: Bool {
        !isClearingSession && !isSwitchingSiteMode && !isCheckingNavigation &&
            panel.attachedSheet == nil && !chat.isChoosingAttachment &&
            extraPanels.allSatisfy(\.canChangeMode)
    }

    @discardableResult
    private func changeMode(to requestedMode: Mode, load: Bool = true) -> Bool {
        guard !isClearingSession, requestedMode == mode || canChangeMode else { return false }
        selectMode(requestedMode)
        if load { loadModeIfNeeded() }
        return true
    }

    private func openMode(_ requestedMode: Mode, fromShortcut: Bool = false) {
        guard !isClearingSession else { return }
        if panel.attachedSheet == nil, !chat.isChoosingAttachment {
            let cursor = NSEvent.mouseLocation
            if fromShortcut, requestedMode != mode, panel.isVisible, !canHideFromShortcut,
               !visibilityAnimation.isConcealing, frameBeforeExpansion == nil,
               placement.followsCursorToAnotherDisplay(from: panel.screen, cursor: cursor) {
                applyFrame(placement.frameForShowing(cursor: cursor, fallback: panel.frame, using: panel.frame.size))
            }
            _ = changeMode(to: requestedMode)
        }
        showPanel()
    }

    @objc private func openChatLink() {
        guard !isClearingSession else { return }
        showPanel(focusChat: false)
        let alert = NSAlert()
        alert.messageText = L10n.text("Открыть разговор ChatGPT")
        let address = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        address.placeholderString = "https://chatgpt.com/c/…"
        alert.accessoryView = address
        alert.addButton(withTitle: L10n.text("Открыть"))
        alert.addButton(withTitle: L10n.text("Отмена")).keyEquivalent = "\u{1B}"
        alert.window.initialFirstResponder = address
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            if let url = URL(string: address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
               let conversation = ChatWebView.conversationURL(from: url) {
                openConversation(conversation)
            } else {
                presentMessage(L10n.text("Нужна ссылка на разговор"), detail: L10n.text("Вставьте прямой адрес разговора на chatgpt.com."))
            }
        }
    }

    @objc private func openInBrowser(_ item: NSMenuItem) {
        if !isClearingSession, let address = conversationPage(for: item)?.conversationURL {
            ChatWebView.openInDefaultBrowser(address)
        }
    }

    @objc private func copyConversationLink(_ item: NSMenuItem) {
        guard !isClearingSession, let page = conversationPage(for: item),
              page.view.window?.attachedSheet == nil, let address = page.conversationURL else { return }
        writeToPasteboard(address.absoluteString)
    }

    @objc private func openInNativeChatGPT(_ item: NSMenuItem) {
        guard !isClearingSession, let page = conversationPage(for: item),
              let window = page.view.window, window.attachedSheet == nil,
              let address = page.conversationURL else { return }
        guard let nativeChatGPT = NativeChatGPT.installedApplication() else {
            ChatWebView.openInDefaultBrowser(address)
            return
        }
        Task { [weak self, weak window] in
            do {
                try await nativeChatGPT.openConversation(address)
            } catch {
                guard let window else { return }
                self?.showNativeChatGPTFallback(for: address, reason: error.localizedDescription, in: window)
            }
        }
    }

    private func showNativeChatGPTFallback(for address: URL, reason: String, in window: NSWindow) {
        guard window.isVisible, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = L10n.text("Не удалось открыть разговор в ChatGPT")
        alert.informativeText = reason
        alert.addButton(withTitle: L10n.text("Открыть в браузере"))
        alert.addButton(withTitle: L10n.text("Закрыть")).keyEquivalent = "\u{1B}"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                ChatWebView.openInDefaultBrowser(address)
            }
        }
    }

    @objc private func confirmClearSession() {
        guard !isClearingSession, panel.attachedSheet == nil, !chat.isChoosingAttachment,
              !extraPanels.contains(where: \.isBusy) else { return }
        showPanel(focusChat: false)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.text("Выйти из ChatGPT в Companion Chat?")
        alert.informativeText = L10n.text("Приложение удалит данные своего веб-сеанса. Чтобы продолжить, потребуется снова войти в ChatGPT.")
        let stay = alert.addButton(withTitle: L10n.text("Отмена"))
        stay.keyEquivalent = "\u{1B}"
        alert.addButton(withTitle: L10n.text("Выйти и очистить")).hasDestructiveAction = true
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else { return }
            isClearingSession = true
            selectionTask?.cancel()
            composerRequests.removeAll()
            dismissSelection()
            Task { [weak self] in
                guard let self else { return }
                defer { isClearingSession = false }
                do {
                    selectMode(.chat)
                    try await regularChat.clearWebSession(
                        including: codexChat,
                        extras: extraPanels.map(\.regularPage),
                        otherModePages: extraPanels.compactMap(\.codexPage)
                    )
                    for instance in extraPanels { instance.resetModeAfterSessionClear() }
                    siteCodexMode = false
                    defaults.removeObject(forKey: Mode.chat.savedPageKey)
                    defaults.removeObject(forKey: Mode.codex.savedPageKey)
                    loadedModes = [.chat]
                    chatNotices.removeAll()
                    downloadNotices.removeAll()
                    updateModeAppearance()
                } catch {
                    presentMessage(L10n.text("Не удалось очистить веб-сеанс"), detail: error.localizedDescription)
                }
            }
        }
    }

    @objc private func openSettings() {
        if settings?.window?.isKeyWindow != true {
            rememberSizeFromInstance = focusedExtraPanel?.number
        }
        if settings == nil {
            settings = SettingsWindow(
                defaults: defaults,
                updaterController: updaterController,
                placement: placement.settings,
                displays: placement.displays,
                onPlacementChange: { [weak self] updated in self?.updateWindowPlacement(updated) },
                onRememberCurrentSize: { [weak self] in self?.rememberCurrentPanelSize() },
                controlsPlacement: controlsPlacement,
                onControlsPlacementChange: { [weak self] placement in
                    self?.defaults.set(placement.rawValue, forKey: "panelControlsPlacement")
                    self?.panelContent?.setControlsPlacement(placement)
                    for instance in self?.extraPanels ?? [] { instance.setControlsPlacement(placement) }
                },
                animationSettings: animationSettings,
                onAnimationChange: { [weak self] updated in
                    guard let data = try? JSONEncoder().encode(updated) else { return }
                    self?.defaults.set(data, forKey: "panelAnimationSettings")
                },
                shortcuts: commands.map { command in
                    let saved = localShortcuts[NSStringFromSelector(command.action)]
                    return (L10n.text(command.title), saved ?? command.shortcut, command.shortcut)
                },
                onShortcut: { [weak self] shortcut in try self?.saveGlobalShortcut(shortcut) },
                onCodexShortcut: { [weak self] shortcut in try self?.saveCodexShortcut(shortcut) },
                onLocalShortcut: { [weak self] index, shortcut in
                    guard let self else { throw ShortcutSettingsError.invalidKey }
                    return try saveLocalShortcut(at: index, shortcut: shortcut)
                },
                onLanguageChange: { [weak self] language in
                    Task { @MainActor in self?.setInterfaceLanguage(language) }
                }
            )
            settings?.interceptRegisteredShortcut = { [weak self] event in
                guard let self else { return false }
                return hotkey.handleLocalKey(event) || codexHotkey.handleLocalKey(event)
            }
        }
        settings?.setCanRememberCurrentSize(panel.isVisible || extraPanels.contains(where: \.isVisible))
        updateGlobalShortcutSettings()
        activate()
        settings?.showWindow(nil)
        settings?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func openShortcutSettings() {
        openSettings()
        settings?.showShortcuts()
    }

    @objc private func openAbout() {
        openSettings()
        settings?.showAbout()
    }

    private func setInterfaceLanguage(_ language: AppLanguage) {
        guard AppLanguage.selected != language else { return }
        AppLanguage.selected = language
        retranslateInterface()
    }

    private func retranslateInterface() {
        renderedLanguage = L10n.effectiveLanguage
        regularChat.setInterfaceLanguage(renderedLanguage)
        codexChat?.setInterfaceLanguage(renderedLanguage)
        for instance in extraPanels {
            instance.setLanguage(renderedLanguage, moreMenu: makePanelMenu(instanceNumber: instance.number))
        }
        let settingsWereVisible = settings?.window?.isVisible == true
        let settingsFrame = settings?.window?.frame
        let wasTypingInChat = panel.isKeyWindow
        settings?.close()
        settings = nil
        notice.removeFromSuperview()
        downloadLabel.removeFromSuperview()
        chat.container.removeFromSuperview()
        configureWindow()
        panelContent?.setExpanded(frameBeforeExpansion != nil)
        configureMenus()
        if settingsWereVisible {
            openSettings()
            settings?.restoreAfterLanguageChange(from: settingsFrame)
        } else if wasTypingInChat {
            chat.focusComposer()
        }
    }

    private func saveGlobalShortcut(_ newShortcut: Shortcut) throws {
        if newShortcut.conflicts(with: codexShortcut) {
            throw ShortcutSettingsError.conflict(newShortcut, "Открыть Codex")
        }
        try checkShortcutConflicts(newShortcut)
        let data = try JSONEncoder().encode(newShortcut)
        try hotkey.register(newShortcut)
        shortcut = newShortcut
        shortcutError = nil
        defaults.set(data, forKey: "shortcut")
        if codexShortcutError != nil {
            registerCodexShortcut()
            Task { @MainActor [weak self] in self?.updateGlobalShortcutSettings() }
        }
    }

    private func updateGlobalShortcutSettings() {
        settings?.updateGlobalShortcuts(
            shortcut, codex: codexShortcut,
            error: shortcutError?.localizedDescription, codexError: codexShortcutError?.localizedDescription
        )
    }

    private func registerCodexShortcut() {
        do {
            try checkCodexShortcut(codexShortcut)
            try codexHotkey.register(codexShortcut)
            codexShortcutError = nil
        } catch {
            codexShortcutError = error
        }
    }

    private func saveCodexShortcut(_ newShortcut: Shortcut) throws {
        try checkCodexShortcut(newShortcut)
        let data = try JSONEncoder().encode(newShortcut)
        try codexHotkey.register(newShortcut)
        codexShortcut = newShortcut
        codexShortcutError = nil
        defaults.set(data, forKey: "codexShortcut")
    }

    private func checkCodexShortcut(_ candidate: Shortcut) throws {
        if candidate.conflicts(with: shortcut) {
            throw ShortcutSettingsError.conflict(candidate, "Показать или скрыть окно")
        }
        try checkShortcutConflicts(candidate)
    }

    private func saveLocalShortcut(at index: Int, shortcut newShortcut: Shortcut?) throws -> Shortcut {
        guard commands.indices.contains(index) else { throw ShortcutSettingsError.invalidKey }
        let command = commands[index]
        let key = NSStringFromSelector(command.action)
        let effective = newShortcut ?? command.shortcut
        guard effective.menuKeyEquivalent != nil else { throw ShortcutSettingsError.invalidKey }
        if effective.conflicts(with: shortcut) {
            throw ShortcutSettingsError.conflict(effective, "Показать или скрыть окно")
        }
        if effective.conflicts(with: codexShortcut) {
            throw ShortcutSettingsError.conflict(effective, "Открыть Codex")
        }
        try checkShortcutConflicts(effective, except: key)
        var updated = localShortcuts
        updated[key] = newShortcut
        let data = try JSONEncoder().encode(updated)
        defaults.set(data, forKey: "localShortcuts")
        localShortcuts = updated
        for item in commandItems[key] ?? [] {
            apply(effective, to: item)
        }
        updateRailShortcutHints()
        return effective
    }

    private func checkShortcutConflicts(_ shortcut: Shortcut, except excludedKey: String? = nil) throws {
        for command in commands {
            let key = NSStringFromSelector(command.action)
            if key != excludedKey, shortcut.conflicts(with: localShortcuts[key] ?? command.shortcut) {
                throw ShortcutSettingsError.conflict(shortcut, command.title)
            }
        }
        for command in editCommands where shortcut.conflicts(with: command.shortcut) {
            throw ShortcutSettingsError.conflict(shortcut, command.title)
        }
    }

    private enum ShortcutSettingsError: LocalizedError {
        case invalidKey
        case conflict(Shortcut, String)

        var errorDescription: String? {
            switch self {
            case .invalidKey: return L10n.text("Эту клавишу нельзя назначить команде меню.")
            case .conflict(let shortcut, let command):
                return L10n.text("%@ уже используется командой «%@».", shortcut.displayName, L10n.text(command))
            }
        }
    }

    private func presentMessage(_ title: String, detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: L10n.text("ОК"))
        alert.beginSheetModal(for: panel)
    }
}
