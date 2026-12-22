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

    private struct PanelDrag {
        let frame: NSRect
        let pointer: NSPoint
        let canSnap: Bool
        let startingSnapFrame: NSRect?
        var moved = false
    }

    private let appInstance: AppInstance
    private let defaults = UserDefaults.standard
    private var updaterController: SPUStandardUpdaterController?
    private let regularChat = ChatWebView()
    private var codexChat: ChatWebView?
    private var mode: Mode = .chat
    private var loadedModes: Set<Mode> = []
    private var chat: ChatWebView { mode == .codex ? codexChat ?? regularChat : regularChat }
    private let panel = CompanionPanel(
        contentRect: NSRect(origin: .zero, size: WindowPlacement.defaultSize),
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )
    private let notice = NSTextField(labelWithString: "")
    private let visibilityAnimation = PanelVisibilityAnimation()
    private var noticeBar: NSView?
    private var panelContent: CompanionPanelContent?
    private var frameBeforeExpansion: NSRect?
    private var isClearingSession = false
    private var statusItem: NSStatusItem?
    private var previousApp: NSRunningApplication?
    private var hiddenAt: Date?
    private var isCheckingReset = false
    private var settings: SettingsWindow?
    private var shortcutError: (any Error)?
    private var codexShortcutError: (any Error)?
    private var renderedLanguage = L10n.effectiveLanguage
    private var pageColorsByMode: [Mode: ChatPageColors] = [:]
    private var chatNotices: [Mode: String] = [:]
    private var shortcut = Shortcut.default
    private var codexShortcut = Shortcut.codexDefault
    private var localShortcuts: [String: Shortcut] = [:]
    private var commandItems: [String: [NSMenuItem]] = [:]
    private var nativeChatGPT: NativeChatGPT?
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
    private lazy var snapPreview: NSPanel = {
        let preview = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        preview.isOpaque = false
        preview.backgroundColor = .clear
        preview.hasShadow = false
        preview.ignoresMouseEvents = true
        preview.isExcludedFromWindowsMenu = true
        preview.level = panel.level
        preview.collectionBehavior = panel.collectionBehavior
        let outline = NSView()
        outline.wantsLayer = true
        outline.layer?.cornerRadius = 14
        outline.layer?.borderWidth = 1
        preview.contentView = outline
        return preview
    }()
    private var panelDrag: PanelDrag?
    private var previewedSnapFrame: NSRect?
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
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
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
            newChat()
        case .codex:
            openCodex()
        case .conversation(let address):
            guard !isClearingSession else { return }
            guard panel.attachedSheet == nil, !chat.isChoosingAttachment else {
                showPanel()
                return
            }
            selectMode(.chat)
            if chat.conversationURL != address {
                loadedModes.insert(.chat)
                chat.load(address)
            }
            showPanel()
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        cancelPanelDrag()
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
        panel.title = "Companion Chat"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        if #available(macOS 11.0, *) { panel.titlebarSeparatorStyle = .none }
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.delegate = self
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.minSize = WindowPlacement.minimumSize
        panel.tabbingMode = .disallowed
        panel.runKeyEquivalent = { [weak self] event in
            self?.runCommand(for: event) ?? false
        }

        notice.lineBreakMode = .byTruncatingTail
        notice.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let noticeBar = NSStackView(views: [notice, button(L10n.text("Повторить попытку"), action: #selector(retry))])
        noticeBar.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        noticeBar.isHidden = true
        self.noticeBar = noticeBar

        let moreMenu = NSMenu()
        moreMenu.addItem(makeItem(L10n.text("Настройки…"), #selector(openSettings)))
        moreMenu.addItem(.separator())
        moreMenu.addItem(makeItem(L10n.text("Выйти и очистить веб-сеанс…"), #selector(confirmClearSession)))
        let content = CompanionPanelContent(
            webView: chat.container, noticeBar: noticeBar,
            closeTarget: self, closeAction: #selector(hide),
            expandTarget: self, expandAction: #selector(toggleExpanded),
            newChatTarget: self, newChatAction: #selector(newChat),
            openInChatGPTTarget: self, openInChatGPTAction: #selector(openInNativeChatGPT),
            openInBrowserTarget: self, openInBrowserAction: #selector(openInBrowser),
            panelActionTarget: self, copyConversationLinkAction: #selector(copyConversationLink),
            switchModeAction: #selector(switchPanelMode),
            moreMenu: moreMenu, controlsPlacement: controlsPlacement,
            onWindowDrag: { [weak self] event in self?.handlePanelDrag(event) }
        )
        panelContent = content
        panel.contentView = content
        refreshNativeChatGPT()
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

    private func connect(_ page: ChatWebView, for pageMode: Mode) {
        page.onConversationURLChange = { [weak self, weak page] _ in
            guard let self, let page else { return }
            if !isClearingSession, let url = page.view.url,
               let destination = ChatWebView.resumeURL(from: url, forCodex: pageMode == .codex) {
                defaults.set(destination.absoluteString, forKey: pageMode.savedPageKey)
            }
            if mode == pageMode { updateConversationButtons() }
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
        panelContent?.setCodexMode(mode == .codex)
        let appearance = pageColorsByMode[mode]
        panelContent?.setPageColors(
            backgroundColor: appearance?.backgroundColor, foregroundColor: appearance?.foregroundColor
        )
        notice.stringValue = chatNotices[mode] ?? ""
        noticeBar?.isHidden = chatNotices[mode] == nil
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
        updateConversationButtons()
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
        addChatItems(to: menu, includeLinkActions: false)
        menu.addItem(.separator())
        menu.addItem(makeItem(L10n.text("Настройки…"), #selector(openSettings)))
        menu.addItem(makeItem(L10n.text("О Companion Chat"), #selector(openAbout)))
        addUpdateMenu(to: menu)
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
    }

    private func refreshNativeChatGPT() {
        nativeChatGPT = NativeChatGPT.installedApplication()
        updateConversationButtons()
    }

    private func updateConversationButtons() {
        panelContent?.setNativeChatGPT(
            icon: nativeChatGPT?.icon, canOpenConversation: !isClearingSession && chat.conversationURL != nil
        )
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if renderedLanguage != L10n.effectiveLanguage {
            retranslateInterface()
        }
        refreshNativeChatGPT()
    }

    private func addChatItems(to menu: NSMenu, includeLinkActions: Bool = true) {
        menu.addItem(makeCommandItem(#selector(newChat)))
        menu.addItem(makeItem(L10n.text("Открыть Codex"), #selector(openCodex)))
        if includeLinkActions {
            menu.addItem(makeItem(L10n.text("Открыть ссылку…"), #selector(openChatLink)))
            menu.addItem(makeItem(L10n.text("Открыть в браузере"), #selector(openInBrowser)))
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
        switch item.action {
        case #selector(toggleAutomaticUpdateChecks):
            guard let updater = updaterController?.updater else { return false }
            item.state = updater.automaticallyChecksForUpdates ? .on : .off
            return true
        case #selector(toggleAutomaticUpdates):
            guard let updater = updaterController?.updater else { return false }
            item.state = updater.automaticallyDownloadsUpdates ? .on : .off
            return updater.automaticallyChecksForUpdates && updater.allowsAutomaticUpdates
        case #selector(openInBrowser): return !isClearingSession && chat.conversationURL != nil
        case #selector(openChatMode), #selector(openCodex):
            item.state = (item.action == #selector(openChatMode) ? mode == .chat : mode == .codex) ? .on : .off
            return !isClearingSession && panel.attachedSheet == nil && !chat.isChoosingAttachment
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
        guard panel.attachedSheet == nil else { return false }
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
        guard event.window === panel, panel.attachedSheet == nil, !chat.isChoosingAttachment else { return event }
        let handled = hotkey.handleLocalKey(event, shortcut: shortcut) ||
            codexHotkey.handleLocalKey(event, shortcut: codexShortcut)
        return handled ? nil : event
    }

    private func button(_ title: String, action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    private var canHideFromShortcut: Bool {
        NSApp.isActive && panel.isKeyWindow && panel.isVisible && !visibilityAnimation.isConcealing
    }

    private func togglePanel() {
        if mode != .chat {
            openMode(.chat, fromShortcut: true)
        } else if canHideFromShortcut {
            hide()
        } else {
            show()
        }
    }

    private func toggleCodexPanel() {
        if mode == .codex, canHideFromShortcut, panel.attachedSheet == nil, !chat.isChoosingAttachment {
            hide()
        } else {
            openMode(.codex, fromShortcut: true)
        }
    }

    @objc private func show() {
        let minutes = defaults.integer(forKey: "resetMinutes")
        guard !isCheckingReset else { return }
        let cursor = NSEvent.mouseLocation
        guard !panel.isVisible, minutes > 0, let hiddenAt,
              Date().timeIntervalSince(hiddenAt) >= TimeInterval(minutes * 60) else {
            showPanel(cursor: cursor)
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
            showPanel(cursor: cursor)
        }
    }

    private func showPanel(focusChat: Bool = true, cursor: NSPoint = NSEvent.mouseLocation) {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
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
        let animation = animationSettings
        visibilityAnimation.reveal(
            panel, style: animation.style, direction: animation.direction,
            durationMilliseconds: animation.timing.revealMilliseconds,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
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
        let animation = animationSettings
        visibilityAnimation.conceal(
            panel, style: animation.style, direction: animation.direction,
            durationMilliseconds: animation.timing.concealMilliseconds,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        ) { [weak self] in
            guard let self else { return }
            let restoreFocus = hadFocus && panel.isKeyWindow && NSApp.isActive
            hiddenAt = Date()
            panel.orderOut(nil)
            settings?.setCanRememberCurrentSize(false)
            finishExpansion()
            if restoreFocus, let previousApp, !previousApp.isTerminated {
                if #available(macOS 14, *) {
                    NSApp.yieldActivation(to: previousApp)
                }
                previousApp.activate(options: [])
            }
        }
    }

    @objc private func closeCurrentWindow() {
        if let window = settings?.window, NSApp.keyWindow === window {
            settings?.close()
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
        hide()
        return false
    }

    func windowDidMove(_ notification: Notification) {
        if panel.isVisible, !isApplyingFrame, frameBeforeExpansion == nil {
            placement.didMove(to: panel.frame)
        }
    }

    func windowDidResize(_ notification: Notification) {
        if panel.isVisible, !isApplyingFrame, frameBeforeExpansion == nil {
            if placement.didResize(to: panel.frame) {
                settings?.updatePlacement(placement.settings)
            }
        }
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        cancelPanelDrag()
        if !isApplyingFrame { finishExpansion() }
    }

    private func handlePanelDrag(_ event: NSEvent) {
        let pointer = panel.convertPoint(toScreen: event.locationInWindow)
        if event.type == .leftMouseDown {
            cancelPanelDrag()
            let frame = panel.frame
            let canSnap = frameBeforeExpansion == nil
            panelDrag = PanelDrag(frame: frame, pointer: pointer, canSnap: canSnap,
                                  startingSnapFrame: canSnap ? placement.snapFrame(for: frame) : nil)
            return
        }

        guard var drag = panelDrag else { return }
        let frame = drag.frame.offsetBy(dx: pointer.x - drag.pointer.x, dy: pointer.y - drag.pointer.y)
        if event.type == .leftMouseDragged {
            drag.moved = drag.moved || frame != drag.frame
            panelDrag = drag
            guard drag.moved else { return }
            applyFrame(frame)
            let target = drag.canSnap ? placement.snapFrame(for: frame, excluding: drag.startingSnapFrame) : nil
            showSnapPreview(at: target)
        } else if event.type == .leftMouseUp {
            cancelPanelDrag()
            guard drag.moved else { return }
            let target = drag.canSnap ? placement.snapFrame(for: frame, excluding: drag.startingSnapFrame) : nil
            let animateSnap = target != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            applyFrame(target ?? frame, animated: animateSnap)
            if frameBeforeExpansion == nil { placement.didMove(to: panel.frame) }
        }
    }

    private func showSnapPreview(at frame: NSRect?) {
        guard frame != previewedSnapFrame else { return }
        previewedSnapFrame = frame
        guard let frame else {
            snapPreview.orderOut(nil)
            return
        }
        panel.effectiveAppearance.performAsCurrentDrawingAppearance {
            snapPreview.contentView?.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.13).cgColor
            snapPreview.contentView?.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.32).cgColor
        }
        snapPreview.setFrame(frame, display: true)
        snapPreview.order(.below, relativeTo: panel.windowNumber)
    }

    private func cancelPanelDrag() {
        panelDrag = nil
        showSnapPreview(at: nil)
    }

    private func finishExpansion() {
        frameBeforeExpansion = nil
        panelContent?.setExpanded(false)
    }

    @objc private func toggleExpanded() {
        guard panel.isVisible, panel.attachedSheet == nil else { return }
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
        guard panel.isVisible, panel.attachedSheet == nil else { return }
        placement.settings.size = WindowPlacement.defaultSize
        settings?.updatePlacement(placement.settings)
        resizePanel(to: WindowPlacement.defaultSize)
    }

    private func resizePanel(to size: NSSize) {
        let previous = frameBeforeExpansion ?? panel.frame
        finishExpansion()
        let resized = placement.frameForResizing(previous, to: size)
        applyFrame(resized)
        placement.didMove(to: resized)
    }

    private func updateWindowPlacement(_ updated: WindowPlacementSettings) {
        let sizeChanged = updated.size != placement.settings.size
        placement.settings = updated
        if sizeChanged, panel.isVisible {
            resizePanel(to: updated.size)
        }
    }

    private func rememberCurrentPanelSize() {
        guard panel.isVisible else { return }
        let frame = panel.frame
        let minimum = WindowPlacement.minimumSize
        placement.settings.size = NSSize(
            width: max(frame.width.rounded(), minimum.width),
            height: max(frame.height.rounded(), minimum.height)
        )
        settings?.updatePlacement(placement.settings)
    }

    @objc private func goBack() {
        guard chat.canGoBack, !isClearingSession, panel.attachedSheet == nil else { return }
        if !panel.isVisible { showPanel(focusChat: false) }
        chat.goBack()
    }

    @objc private func goForward() {
        guard chat.canGoForward, !isClearingSession, panel.attachedSheet == nil else { return }
        if !panel.isVisible { showPanel(focusChat: false) }
        chat.goForward()
    }

    private func applyFrame(_ frame: NSRect, animated: Bool = false) {
        guard frame != panel.frame else { return }
        isApplyingFrame = true
        defer { isApplyingFrame = false }
        panel.setFrame(frame, display: panel.isVisible, animate: animated)
    }

    @objc private func retry() {
        guard !isClearingSession else { return }
        noticeBar?.isHidden = true
        chat.retry()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func newChat() {
        guard !isClearingSession, panel.attachedSheet == nil, !chat.isChoosingAttachment else { return }
        selectMode(.chat)
        loadedModes.insert(.chat)
        chat.load(ChatWebView.homeURL)
        showPanel()
    }

    @objc private func openChatMode() {
        openMode(.chat)
    }

    @objc private func openCodex() {
        openMode(.codex)
    }

    @objc private func switchPanelMode() {
        openMode(mode == .chat ? .codex : .chat)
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
            selectMode(requestedMode)
            loadModeIfNeeded()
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
                selectMode(.chat)
                loadedModes.insert(.chat)
                chat.load(conversation)
                showPanel()
            } else {
                presentMessage(L10n.text("Нужна ссылка на разговор"), detail: L10n.text("Вставьте прямой адрес разговора на chatgpt.com."))
            }
        }
    }

    @objc private func openInBrowser() {
        if let address = chat.conversationURL {
            ChatWebView.openInDefaultBrowser(address)
        }
    }

    @objc private func copyConversationLink() {
        guard !isClearingSession, panel.attachedSheet == nil, let address = chat.conversationURL else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(address.absoluteString, forType: .string)
    }

    @objc private func openInNativeChatGPT() {
        guard !isClearingSession, panel.attachedSheet == nil, let address = chat.conversationURL else { return }
        refreshNativeChatGPT()
        guard let nativeChatGPT else {
            ChatWebView.openInDefaultBrowser(address)
            return
        }
        Task { [weak self] in
            do {
                try await nativeChatGPT.openConversation(address)
            } catch {
                self?.showNativeChatGPTFallback(for: address, reason: error.localizedDescription)
            }
        }
    }

    private func showNativeChatGPTFallback(for address: URL, reason: String) {
        guard panel.attachedSheet == nil else { return }
        showPanel(focusChat: false)
        let alert = NSAlert()
        alert.messageText = L10n.text("Не удалось открыть разговор в ChatGPT")
        alert.informativeText = reason
        alert.addButton(withTitle: L10n.text("Открыть в браузере"))
        alert.addButton(withTitle: L10n.text("Закрыть")).keyEquivalent = "\u{1B}"
        alert.beginSheetModal(for: panel) { response in
            if response == .alertFirstButtonReturn {
                ChatWebView.openInDefaultBrowser(address)
            }
        }
    }

    @objc private func confirmClearSession() {
        guard !isClearingSession, panel.attachedSheet == nil, !chat.isChoosingAttachment else { return }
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
            updateConversationButtons()
            Task { [weak self] in
                guard let self else { return }
                defer {
                    isClearingSession = false
                    updateConversationButtons()
                }
                do {
                    selectMode(.chat)
                    try await regularChat.clearWebSession(including: codexChat)
                    defaults.removeObject(forKey: Mode.chat.savedPageKey)
                    defaults.removeObject(forKey: Mode.codex.savedPageKey)
                    loadedModes = [.chat]
                    chatNotices.removeAll()
                    updateModeAppearance()
                } catch {
                    presentMessage(L10n.text("Не удалось очистить веб-сеанс"), detail: error.localizedDescription)
                }
            }
        }
    }

    @objc private func openSettings() {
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
        settings?.setCanRememberCurrentSize(panel.isVisible)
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
        let settingsWereVisible = settings?.window?.isVisible == true
        let settingsFrame = settings?.window?.frame
        let wasTypingInChat = panel.isKeyWindow
        settings?.close()
        settings = nil
        notice.removeFromSuperview()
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

@MainActor
private final class CompanionPanel: NSPanel {
    var runKeyEquivalent: ((NSEvent) -> Bool)?
    var cancelAction: (() -> Bool)?

    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval {
        0.18
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        runKeyEquivalent?(event) == true || super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if cancelAction?() != true {
            super.cancelOperation(sender)
        }
    }
}
