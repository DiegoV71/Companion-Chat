import AppKit
import Carbon
import Sparkle
import UniformTypeIdentifiers

@MainActor
final class SettingsWindow: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSTextFieldDelegate {
    @MainActor
    private struct AnimationDurationControl {
        let label: String
        let timing: WritableKeyPath<PanelAnimationTiming, Int>
        let slider = NSSlider()
        let field = NSTextField()
    }

    private enum Pane: String, CaseIterable {
        case general
        case window
        case shortcuts
        case api
        case pageScripts
        case about

        var identifier: NSToolbarItem.Identifier { .init(rawValue) }

        var title: String {
            switch self {
            case .general: return L10n.text("Основные")
            case .window: return L10n.text("Окно")
            case .shortcuts: return L10n.text("Сочетания клавиш")
            case .api: return "API"
            case .pageScripts: return L10n.text("Скрипты страниц")
            case .about: return L10n.text("О приложении")
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .window: return "macwindow"
            case .shortcuts: return "keyboard"
            case .api: return "link"
            case .pageScripts: return "chevron.left.forwardslash.chevron.right"
            case .about: return "info.circle"
            }
        }
    }

    private enum ShortcutCommand {
        case chat, codex, local(Int)
    }

    @MainActor
    private final class ShortcutRow {
        let command: ShortcutCommand
        let title: String
        let defaultShortcut: Shortcut
        var shortcut: Shortcut
        var error: String?
        var errorDetail: String?
        var registrationError: String?
        let record = NSButton()
        let reset = NSButton()
        let cancel = NSButton()
        let notice = SettingsShortcutNotice()

        init(_ command: ShortcutCommand, title: String, shortcut: Shortcut, defaultShortcut: Shortcut) {
            self.command = command
            self.title = title
            self.shortcut = shortcut
            self.defaultShortcut = defaultShortcut
        }
    }

    private final class SettingsDocument: NSView {
        override var isFlipped: Bool { true }
    }

    private let scrollView = NSScrollView()
    private let languageMenu = NSPopUpButton()
    private let loginNote = SettingsForm.note(width: SettingsForm.rowWidth - 30)
    private let directionNote = SettingsForm.note(width: 350)
    private let motionNote = SettingsForm.note()
    private var motionRow: NSView?
    private var workspaceObserver: NSObjectProtocol?
    private weak var foregroundDialog: NSWindow?
    private var isLayingOut = false
    private let defaults: UserDefaults
    private let updaterController: SPUStandardUpdaterController?
    private let onPlacementChange: (WindowPlacementSettings) -> Void
    private let onRememberCurrentSize: () -> Void
    private let onControlsPlacementChange: (PanelControlsPlacement) -> Void
    private var controlsPlacement: PanelControlsPlacement
    private let onAnimationChange: (PanelAnimationSettings) -> Void
    private var animationSettings: PanelAnimationSettings
    private let animationDirectionMenu = NSPopUpButton()
    private let animationDurations = [
        AnimationDurationControl(label: L10n.text("Появление"), timing: \.revealMilliseconds),
        AnimationDurationControl(label: L10n.text("Скрытие"), timing: \.concealMilliseconds)
    ]
    private var placement: WindowPlacementSettings
    private var displays: [WindowDisplay] = []
    private let screenMenu = NSPopUpButton()
    private let anchorMenu = NSPopUpButton()
    private let rememberButton = NSButton(checkboxWithTitle: L10n.text("Запоминать положение на каждом экране"), target: nil, action: nil)
    private let horizontalInsetField = NSTextField()
    private let verticalInsetField = NSTextField()
    private let widthField = NSTextField()
    private let heightField = NSTextField()
    private let rememberSizeButton = NSButton(
        checkboxWithTitle: L10n.text("Запоминать размер после изменения окна"), target: nil, action: nil
    )
    private let rememberCurrentSizeButton = NSButton(
        title: L10n.text("Запомнить текущий размер"), target: nil, action: nil
    )
    private let displayNote = SettingsForm.note(width: SettingsForm.rowWidth - 22)
    private let launchAtLoginButton = NSButton(
        checkboxWithTitle: "", target: nil, action: nil
    )
    private let selectionShortcutButton = NSButton(
        checkboxWithTitle: L10n.text("Вставлять выделенный текст при открытии чата"), target: nil, action: nil
    )
    private let selectionPermissionStatus = SettingsForm.label("", size: 12)
    private let selectionPermissionButton = NSButton(
        title: L10n.text("Дать разрешение…"), target: nil, action: nil
    )
    private var isUpdatingLaunchAtLogin = false
    private var launchAtLoginStatus: LaunchAtLogin.Status = .unavailable
    private var panes: [Pane: NSStackView] = [:]
    private var selectedPane: Pane = .general
    private let onShortcut: (Shortcut) throws -> Void
    private let onCodexShortcut: (Shortcut) throws -> Void
    private let onLocalShortcut: (Int, Shortcut?) throws -> Shortcut
    private let onLanguageChange: (AppLanguage) -> Void
    private let resetMenu = NSPopUpButton()
    private let confirmInstanceCloseButton = NSButton(
        checkboxWithTitle: L10n.text("Подтверждать закрытие дополнительных окон"), target: nil, action: nil
    )
    private let shortcutRows: [ShortcutRow]
    private var recordingRow: ShortcutRow?
    private var captureMonitor: Any?
    var isRecordingShortcut: Bool { recordingRow != nil && window?.isKeyWindow == true }
    private let resetOptions = [0, 5, 15, 30, 60]
    private let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private let appBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    private let appAuthor = Bundle.main.object(forInfoDictionaryKey: "CompanionChatAuthor") as? String
    private let copyVersionFeedback = SettingsForm.label("", size: 12)
    private var apiCopyNotices: [String: NSTextField] = [:]
    private weak var visibleAPICopyNotice: NSTextField?
    private var apiCopyFeedbackTask: Task<Void, Never>?

    init(
        defaults: UserDefaults,
        updaterController: SPUStandardUpdaterController?,
        placement: WindowPlacementSettings,
        displays: [WindowDisplay],
        onPlacementChange: @escaping (WindowPlacementSettings) -> Void,
        onRememberCurrentSize: @escaping () -> Void,
        controlsPlacement: PanelControlsPlacement,
        onControlsPlacementChange: @escaping (PanelControlsPlacement) -> Void,
        animationSettings: PanelAnimationSettings,
        onAnimationChange: @escaping (PanelAnimationSettings) -> Void,
        shortcuts: [(title: String, shortcut: Shortcut, defaultShortcut: Shortcut)],
        onShortcut: @escaping (Shortcut) throws -> Void,
        onCodexShortcut: @escaping (Shortcut) throws -> Void,
        onLocalShortcut: @escaping (Int, Shortcut?) throws -> Shortcut,
        onLanguageChange: @escaping (AppLanguage) -> Void = { _ in }
    ) {
        self.defaults = defaults
        self.updaterController = updaterController
        self.placement = placement
        self.onPlacementChange = onPlacementChange
        self.onRememberCurrentSize = onRememberCurrentSize
        self.controlsPlacement = controlsPlacement
        self.onControlsPlacementChange = onControlsPlacementChange
        self.animationSettings = animationSettings
        self.onAnimationChange = onAnimationChange
        self.onShortcut = onShortcut
        self.onCodexShortcut = onCodexShortcut
        self.onLocalShortcut = onLocalShortcut
        self.onLanguageChange = onLanguageChange
        shortcutRows = [
            ShortcutRow(.chat, title: L10n.text("Показать или скрыть окно"),
                        shortcut: .default, defaultShortcut: .default),
            ShortcutRow(.codex, title: L10n.text("Открыть Codex"),
                        shortcut: .codexDefault, defaultShortcut: .codexDefault)
        ] + shortcuts.enumerated().map { index, binding in
            ShortcutRow(.local(index), title: binding.title,
                        shortcut: binding.shortcut, defaultShortcut: binding.defaultShortcut)
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: SettingsForm.width, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)
        window.title = L10n.text("Настройки Companion Chat")
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.level = Self.settingsLevel

        NotificationCenter.default.addObserver(
            self, selector: #selector(updateSettingsLevel(_:)),
            name: NSWindow.didBecomeKeyNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(restoreSettingsLevel(_:)),
            name: NSWindow.willCloseNotification, object: nil
        )

        let toolbar = NSToolbar(identifier: "CompanionChatSettings")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconAndLabel
        window.toolbar = toolbar
        window.toolbarStyle = .preference
        window.autorecalculatesKeyViewLoop = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        window.contentView = scrollView

        panes[.general] = makeGeneralPane()
        panes[.window] = makeWindowPane()
        panes[.shortcuts] = makeShortcutsPane()
        panes[.api] = makeAPIPane()
        panes[.about] = makeAboutPane()
        updateDisplays(displays)
        let initialPane = defaults.string(forKey: "settingsPane").flatMap(Pane.init(rawValue:)) ?? .general
        showPane(initialPane)
        window.center()
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateReduceMotion() }
        }
    }

    deinit {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
        if let captureMonitor { NSEvent.removeMonitor(captureMonitor) }
    }

    private static let settingsLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)

    @objc private func updateSettingsLevel(_ notification: Notification) {
        guard let window, let keyWindow = notification.object as? NSWindow else { return }
        if keyWindow === window || keyWindow is CompanionPanel || keyWindow.sheetParent === window {
            foregroundDialog = nil
            window.level = Self.settingsLevel
        } else {
            // Sparkle presents update windows at the normal level.
            foregroundDialog = keyWindow
            window.level = .normal
            if window.isVisible, keyWindow.level == .normal {
                window.order(.below, relativeTo: keyWindow.windowNumber)
            }
        }
    }

    @objc private func restoreSettingsLevel(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow, closingWindow === foregroundDialog else { return }
        foregroundDialog = nil
        window?.level = Self.settingsLevel
    }

    private func makeGeneralPane() -> NSStackView {
        let title = L10n.text("Язык интерфейса")
        languageMenu.setAccessibilityLabel(title)
        SettingsForm.popup(languageMenu)
        let languages = AppLanguage.allCases
        languageMenu.addItems(withTitles: languages.map {
            $0 == .system ? L10n.text("Язык системы") : $0.title
        })
        if let index = languages.firstIndex(of: AppLanguage.selected) {
            languageMenu.selectItem(at: index)
        }
        languageMenu.target = self
        languageMenu.action = #selector(changeLanguage(_:))
        let explanation = SettingsForm.note(L10n.text("В приложении и в панели ChatGPT"), width: 350)
        let languageLabel = SettingsForm.vertical([SettingsForm.label(title, weight: .medium), explanation])
        var languageControls: [NSView] = [languageMenu]
        if AppLanguage.selected == .system {
            let current = SettingsForm.note(
                L10n.text("Сейчас используется %@", L10n.effectiveLanguage.title),
                width: SettingsForm.menuWidth
            )
            current.alignment = .right
            languageControls.append(current)
        }
        let language = SettingsForm.row(languageLabel, SettingsForm.vertical(languageControls), height: 60)

        let appearanceMenu = NSPopUpButton()
        SettingsForm.popup(appearanceMenu)
        let appearances = AppAppearance.allCases
        appearanceMenu.addItems(withTitles: appearances.map(\.title))
        appearanceMenu.selectItem(at: appearances.firstIndex(of: AppAppearance.selected(in: defaults)) ?? 0)
        appearanceMenu.target = self
        appearanceMenu.action = #selector(changeAppearance(_:))
        let appearance = SettingsForm.labeled(L10n.text("Оформление"), control: appearanceMenu)

        let loginTitle = L10n.text("Запускать при входе в систему")
        launchAtLoginButton.setAccessibilityLabel(loginTitle)
        launchAtLoginButton.target = self
        launchAtLoginButton.action = #selector(changeLaunchAtLogin)
        loginNote.isHidden = true
        let loginLabel = SettingsForm.vertical([SettingsForm.label(loginTitle, weight: .medium), loginNote])
        let login = SettingsForm.row(loginLabel, launchAtLoginButton, height: 49)

        selectionShortcutButton.target = self
        selectionShortcutButton.action = #selector(changeSelectionShortcut)
        selectionPermissionStatus.textColor = .secondaryLabelColor
        selectionPermissionButton.target = self
        selectionPermissionButton.action = #selector(requestSelectionPermission)
        selectionPermissionButton.bezelStyle = .rounded
        updateSelectionPermission()
        let permission = SettingsForm.horizontal([selectionPermissionStatus, selectionPermissionButton])
        let selection = SettingsForm.row(selectionShortcutButton, permission)
        return SettingsForm.pane([
            SettingsForm.group([language, appearance, login]),
            SettingsForm.group([selection]),
            SettingsForm.section(L10n.text("Микрофон"), [makeDictationEchoCancellationRow()])
        ])
    }

    private func makeDictationEchoCancellationRow() -> NSView {
        let title = L10n.text("Эхоподавление при диктовке")
        let hint = L10n.text("Эхоподавление может задержать начало записи при голосовом вводе.")
        let toggle = NSSwitch()
        toggle.state = defaults.bool(forKey: ChatDictationAudio.preferenceKey) ? .on : .off
        toggle.setAccessibilityLabel(title)
        toggle.setAccessibilityHelp(hint)
        toggle.target = self
        toggle.action = #selector(changeDictationEchoCancellation(_:))

        let details = SettingsForm.vertical([
            SettingsForm.label(title, weight: .medium),
            SettingsForm.note(hint, width: SettingsForm.rowWidth - 90)
        ], spacing: 2)
        return SettingsForm.row(details, toggle, height: 50)
    }

    @objc private func changeDictationEchoCancellation(_ sender: NSSwitch) {
        defaults.set(sender.state == .on, forKey: ChatDictationAudio.preferenceKey)
        NotificationCenter.default.post(name: ChatDictationAudio.preferencesChanged, object: nil)
    }

    @objc private func changeSelectionShortcut() {
        guard SelectionShortcut.hasPermission else {
            updateSelectionPermission()
            return
        }
        defaults.set(selectionShortcutButton.state == .on, forKey: SelectionShortcut.enabledKey)
    }

    @objc private func requestSelectionPermission() {
        SelectionShortcut.requestPermission()
    }

    func updateSelectionPermission() {
        let granted = SelectionShortcut.hasPermission
        selectionShortcutButton.isEnabled = granted
        selectionShortcutButton.state = granted && defaults.bool(forKey: SelectionShortcut.enabledKey) ? .on : .off
        selectionPermissionStatus.stringValue = granted
            ? L10n.text("Универсальный доступ: разрешён")
            : L10n.text("Универсальный доступ: не разрешён")
        selectionPermissionButton.isEnabled = !granted
    }

    @objc private func changeLanguage(_ sender: NSPopUpButton) {
        let choices = AppLanguage.allCases
        let index = sender.indexOfSelectedItem
        guard choices.indices.contains(index) else { return }
        onLanguageChange(choices[index])
    }

    @objc private func changeAppearance(_ sender: NSPopUpButton) {
        let options = AppAppearance.allCases
        let index = sender.indexOfSelectedItem
        guard options.indices.contains(index) else { return }
        options[index].set(in: defaults)
    }

    private var versionDetails: String? {
        switch (appVersion, appBuild) {
        case let (.some(version), .some(build)): return L10n.text("Версия %@, сборка %@", version, build)
        case let (.some(version), nil): return L10n.text("Версия %@", version)
        case let (nil, .some(build)): return L10n.text("Сборка %@", build)
        case (nil, nil): return nil
        }
    }

    private func makeAboutPane() -> NSStackView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        icon.setAccessibilityElement(false)
        let name = SettingsForm.label("Companion Chat", size: 23, weight: .semibold)
        let version = SettingsForm.label(versionDetails ?? L10n.text("Сведения о версии недоступны"), weight: .medium)
        version.textColor = .secondaryLabelColor
        var metadata: [NSView] = [name, version]
        if let appAuthor, !appAuthor.isEmpty {
            let author = SettingsForm.label(L10n.text("Автор — %@", appAuthor), size: 12)
            author.textColor = .secondaryLabelColor
            metadata.append(author)
        }

        let copy = NSButton(title: L10n.text("Скопировать версию"), target: self, action: #selector(copyAppVersion))
        copy.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
        copy.imagePosition = .imageLeading
        copy.bezelStyle = .rounded
        copy.setAccessibilityLabel(L10n.text("Скопировать версию"))
        copy.toolTip = L10n.text("Скопировать версию и сборку")
        copy.isEnabled = versionDetails != nil
        copyVersionFeedback.textColor = .secondaryLabelColor
        copyVersionFeedback.isHidden = true
        let copyControls = SettingsForm.vertical([copy, copyVersionFeedback])
        copyControls.alignment = .trailing

        let identity = SettingsForm.horizontal([icon, SettingsForm.vertical(metadata, spacing: 3)], spacing: 15)
        let header = SettingsForm.row(identity, copyControls, height: 96)
        var sections: [NSView] = [SettingsForm.group([header]), makeUpdatesSection()]
        if let appVersion {
            sections.append(makeReleaseNotesSection(version: appVersion))
        }
        return SettingsForm.pane(sections)
    }

    private func makeReleaseNotesSection(version: String) -> NSStackView {
        let release = SettingsForm.label(L10n.text("Версия %@", version), weight: .semibold)
        var changes = L10n.releaseNotes(for: version).map { change -> NSView in
            let bullet = SettingsForm.label("•", size: 12)
            bullet.textColor = .secondaryLabelColor
            bullet.setAccessibilityElement(false)
            let label = SettingsForm.note(change, width: SettingsForm.rowWidth - 17)
            label.textColor = .labelColor
            let row = SettingsForm.horizontal([bullet, label])
            row.alignment = .top
            return row
        }
        if changes.isEmpty {
            let link = NSButton(title: L10n.text("Описание релиза на GitHub"), target: self, action: #selector(openGitHubRelease))
            link.bezelStyle = .rounded
            changes.append(link)
        }
        let history = SettingsForm.vertical([release] + changes, spacing: 5)
        history.edgeInsets = NSEdgeInsets(top: 12, left: 0, bottom: 13, right: 0)
        return SettingsForm.section(L10n.text("Что нового"), [SettingsForm.row(history)])
    }

    @objc private func openGitHubRelease() {
        guard let appVersion else { return }
        let releases = URL(string: "https://github.com/DiegoV71/Companion-Chat/releases/tag")!
        NSWorkspace.shared.open(releases.appendingPathComponent("v\(appVersion)"))
    }

    private func makeUpdatesSection() -> NSStackView {
        let title = L10n.text("Обновления")
        guard let updaterController else {
            let note = SettingsForm.note(L10n.text("Обновления недоступны в этой сборке."))
            return SettingsForm.section(title, [SettingsForm.row(note, height: 40)])
        }

        let updater = updaterController.updater
        let check = NSButton(title: L10n.text("Проверить обновления…"), target: updaterController,
                             action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)))
        check.bezelStyle = .rounded
        check.bind(.enabled, to: updater, withKeyPath: #keyPath(SPUUpdater.canCheckForUpdates))

        let checkAutomatically = NSButton(checkboxWithTitle: L10n.text("Проверять автоматически"), target: nil, action: nil)
        checkAutomatically.bind(.value, to: updater, withKeyPath: #keyPath(SPUUpdater.automaticallyChecksForUpdates))

        let installAutomatically = NSButton(checkboxWithTitle: L10n.text("Устанавливать автоматически"), target: nil, action: nil)
        installAutomatically.bind(.value, to: updater, withKeyPath: #keyPath(SPUUpdater.automaticallyDownloadsUpdates))
        installAutomatically.bind(.enabled, to: updater, withKeyPath: #keyPath(SPUUpdater.allowsAutomaticUpdates))

        let controls = SettingsForm.vertical([
            SettingsForm.row(checkAutomatically, check, height: 24),
            installAutomatically,
        ], spacing: 3)
        controls.edgeInsets = NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        return SettingsForm.section(title, [SettingsForm.row(controls)])
    }

    @objc private func copyAppVersion() {
        guard let versionDetails else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString("Companion Chat — \(versionDetails)", forType: .string) {
            copyVersionFeedback.stringValue = L10n.text("Версия скопирована")
            copyVersionFeedback.isHidden = false
            announce(copyVersionFeedback.stringValue)
        }
    }

    private func makeShortcutsPane() -> NSStackView {
        let rows = shortcutRows.enumerated().map { index, binding -> NSView in
            let button = binding.record
            button.target = self
            button.action = #selector(beginRecording(_:))
            button.tag = index
            button.bezelStyle = .rounded
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 144).isActive = true
            button.toolTip = L10n.text("Изменить сочетание «%@»", binding.title)

            let reset = binding.reset
            reset.target = self
            reset.action = #selector(resetShortcut(_:))
            reset.tag = index
            reset.bezelStyle = .rounded
            reset.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: nil)
            reset.widthAnchor.constraint(equalToConstant: 29).isActive = true
            reset.setAccessibilityLabel(L10n.text(
                "Восстановить сочетание «%@» по умолчанию (%@)", binding.title, binding.defaultShortcut.spokenName
            ))
            reset.toolTip = L10n.text(
                "Восстановить сочетание «%@» по умолчанию (%@)", binding.title, binding.defaultShortcut.displayName
            )

            let cancel = binding.cancel
            cancel.title = L10n.text("Отмена")
            cancel.target = self
            cancel.action = #selector(cancelShortcutRecording)
            cancel.bezelStyle = .rounded
            cancel.isHidden = true

            let label = SettingsForm.label(binding.title, weight: index < 2 ? .medium : .regular)
            let controls = SettingsForm.horizontal([button, reset, cancel], spacing: 7)
            let edit = SettingsForm.row(label, controls, height: index < 2 ? 36 : 34)
            return SettingsForm.vertical([edit, binding.notice], spacing: 0)
        }
        updateShortcutRows()
        return SettingsForm.pane([
            SettingsForm.section(L10n.text("Глобальные"), Array(rows.prefix(2)),
                                 subtitle: L10n.text("Работают из любого приложения")),
            SettingsForm.section(L10n.text("Команды Companion Chat"), Array(rows.dropFirst(2)),
                                 subtitle: L10n.text("Действуют, когда приложение активно"))
        ])
    }

    private func makePageScriptsPane() -> NSStackView {
        let addScript = NSButton(title: L10n.text("Добавить скрипт…"),
                                  target: self, action: #selector(addPageScript))
        let actions = NSButton(title: "…", target: self, action: #selector(showPageScriptActions(_:)))
        let guide = L10n.text("Руководство по скриптам")
        let documentation = NSButton(title: "\(guide) ↗",
                                     target: self, action: #selector(openPageScriptDocumentation))
        addScript.bezelStyle = .rounded
        addScript.bezelColor = .controlAccentColor
        actions.bezelStyle = .rounded
        actions.setAccessibilityLabel(L10n.text("Действия со скриптами"))
        documentation.bezelStyle = .inline
        documentation.contentTintColor = .linkColor
        documentation.setAccessibilityRole(.link)
        documentation.setAccessibilityLabel(guide)
        let instructions = SettingsForm.note(
            L10n.text("Добавляйте только доверенные файлы .js. Новые скрипты выключены по умолчанию."),
            width: SettingsForm.rowWidth - 210
        )
        let scripts = PageScript.available
        let custom = scripts.filter { !$0.isBuiltIn }
        let intro: NSView
        if custom.isEmpty {
            let emptyState = SettingsForm.label(L10n.text("Пока нет пользовательских скриптов"), weight: .medium)
            intro = SettingsForm.vertical([emptyState, instructions], spacing: 3)
        } else {
            intro = instructions
        }
        let controls = SettingsForm.horizontal([addScript, actions], spacing: 6)
        var customRows: [NSView] = [SettingsForm.row(intro, controls, height: 62)]
        if !custom.isEmpty {
            customRows += pageScriptRows(custom)
            customRows.append(SettingsForm.row(SettingsForm.note(
                L10n.text("Изменения скрипта без функции очистки исчезнут после перезагрузки страницы.")
            ), height: 40))
        }
        return SettingsForm.pane([
            SettingsForm.section(L10n.text("Встроенные скрипты"), pageScriptRows(scripts.filter(\.isBuiltIn))),
            SettingsForm.vertical([
                SettingsForm.section(L10n.text("Пользовательские скрипты"), customRows),
                documentation
            ], spacing: 7)
        ])
    }

    @objc private func showPageScriptActions(_ sender: NSButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: L10n.text("Открыть папку скриптов"),
                     action: #selector(openPageScriptsFolder), keyEquivalent: "").target = self
        menu.addItem(withTitle: L10n.text("Обновить список"),
                     action: #selector(refreshPageScripts), keyEquivalent: "").target = self
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.minX, y: sender.bounds.minY), in: sender)
    }

    private func pageScriptRows(_ scripts: [PageScript]) -> [NSView] {
        if scripts.isEmpty {
            return [SettingsForm.row(SettingsForm.note(L10n.text("Здесь пока нет скриптов.")))]
        }
        let header = SettingsForm.row(
            SettingsForm.label(L10n.text("Скрипт"), weight: .semibold),
            SettingsForm.label(L10n.text("Включён"), weight: .semibold)
        )
        let rows = scripts.map { script in
            let title = SettingsForm.label(script.title, weight: .medium)
            title.lineBreakMode = .byTruncatingTail
            title.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsForm.rowWidth - 90).isActive = true
            let details = SettingsForm.vertical([
                title,
                SettingsForm.note(script.description, width: SettingsForm.rowWidth - 90)
            ], spacing: 2)
            let toggle = NSSwitch()
            toggle.identifier = .init(script.id)
            toggle.state = script.isEnabled(in: defaults) ? .on : .off
            toggle.setAccessibilityLabel(script.title)
            toggle.target = self
            toggle.action = #selector(changePageScript(_:))
            return SettingsForm.row(details, toggle, height: 50)
        }
        return [header] + rows
    }

    @objc private func addPageScript() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = L10n.text("Добавить скрипт…")
        panel.prompt = L10n.text("Добавить")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.javaScript]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            do {
                try PageScript.importCustomScript(from: url)
                refreshPageScripts()
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = L10n.text("Не удалось добавить скрипт")
                alert.beginSheetModal(for: window, completionHandler: nil)
            }
        }
    }

    @objc private func openPageScriptDocumentation() {
        let url = URL(string: "https://github.com/DiegoV71/Companion-Chat/blob/main/docs/page-scripts.md")!
        NSWorkspace.shared.open(url)
    }

    @objc private func openPageScriptsFolder() {
        do {
            try PageScript.openCustomDirectory()
        } catch {
            guard let window else { return }
            let alert = NSAlert(error: error)
            alert.messageText = L10n.text("Не удалось открыть папку скриптов")
            alert.beginSheetModal(for: window, completionHandler: nil)
        }
    }

    @objc private func refreshPageScripts() {
        PageScript.refresh()
        showPane(.pageScripts)
    }

    @objc private func changePageScript(_ sender: NSSwitch) {
        guard let id = sender.identifier?.rawValue,
              let script = PageScript.available.first(where: { $0.id == id }) else { return }
        script.setEnabled(sender.state == .on, in: defaults)
    }

    private func makeAPIPane() -> NSStackView {
        SettingsForm.pane([
            SettingsForm.note(L10n.text("Используйте эти ссылки в «Командах» и других приложениях."),
                              width: SettingsForm.groupWidth),
            SettingsForm.section(L10n.text("Команды"), CompanionDeepLink.commandLinks.map { makeAPILinkRow($0) }),
            SettingsForm.section(
                L10n.text("Передача промпта"),
                CompanionDeepLink.promptLinks.map { makeAPILinkRow($0) },
                subtitle: L10n.text("В основной панели prompt использует текущий чат, new-chat создаёт новый. Передайте text в URL-кодировке. Флаг send=true отправляет промпт, если поле пустое, нет вложений и не идёт ответ.")
            ),
            SettingsForm.section(
                L10n.text("Конкретный разговор"), CompanionDeepLink.conversationLinks.map { makeAPILinkRow($0, isTemplate: true) }
            )
        ])
    }

    private func makeAPILinkRow(_ link: CompanionDeepLink.SettingsLink, isTemplate: Bool = false) -> NSView {
        let title = L10n.text(link.titleKey)
        let address = SettingsForm.label(link.address, size: 12)
        address.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        address.textColor = .secondaryLabelColor
        address.isSelectable = true
        let details = SettingsForm.vertical([SettingsForm.label(title, weight: .medium), address], spacing: 3)
        let copy = NSButton(title: L10n.text(isTemplate ? "Копировать шаблон" : "Копировать ссылку"),
                            target: self, action: #selector(copyAPILink(_:)))
        copy.bezelStyle = .rounded
        copy.identifier = NSUserInterfaceItemIdentifier(link.address)
        copy.setAccessibilityLabel(L10n.text(isTemplate ? "Копировать шаблон «%@»" : "Копировать ссылку «%@»", title))
        let feedback = SettingsForm.label(L10n.text(isTemplate ? "Шаблон скопирован" : "Ссылка скопирована"), size: 12)
        feedback.textColor = .secondaryLabelColor
        feedback.isHidden = true
        apiCopyNotices[link.address] = feedback

        let actions = SettingsForm.horizontal([feedback, copy])
        let row = SettingsForm.row(details, actions, height: 38)
        let views: [NSView] = [row] + (link.detailKey.map { [SettingsForm.note(L10n.text($0))] } ?? [])
        let group = SettingsForm.vertical(views, spacing: 2)
        group.edgeInsets = NSEdgeInsets(top: 7, left: 0, bottom: 7, right: 0)
        return group
    }

    @objc private func copyAPILink(_ sender: NSButton) {
        guard let address = sender.identifier?.rawValue, let feedback = apiCopyNotices[address] else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        guard pasteboard.setString(address, forType: .string) else { return }

        apiCopyFeedbackTask?.cancel()
        visibleAPICopyNotice?.isHidden = true
        visibleAPICopyNotice = feedback
        feedback.isHidden = false
        announce(feedback.stringValue)
        apiCopyFeedbackTask = Task { [weak self, weak feedback] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            feedback?.isHidden = true
            self?.visibleAPICopyNotice = nil
        }
    }

    private func makeWindowPane() -> NSStackView {
        let placements = PanelControlsPlacement.allCases
        let controls = NSSegmentedControl(
            labels: placements.map(\.title), trackingMode: .selectOne, target: self,
            action: #selector(changeControlsPlacement(_:))
        )
        controls.selectedSegment = placements.firstIndex(of: controlsPlacement) ?? 0

        screenMenu.target = self
        screenMenu.action = #selector(changeScreen)
        SettingsForm.popup(screenMenu)
        anchorMenu.target = self
        anchorMenu.action = #selector(changeAnchor)
        SettingsForm.popup(anchorMenu)
        let anchors = WindowPlacementSettings.Anchor.allCases
        anchorMenu.addItems(withTitles: anchors.map(\.title))
        if let index = anchors.firstIndex(of: placement.anchor) { anchorMenu.selectItem(at: index) }

        rememberButton.target = self
        rememberButton.action = #selector(changeRememberPosition)
        rememberButton.state = placement.rememberPosition ? .on : .off
        let noteInset = NSView()
        noteInset.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let noteRow = SettingsForm.horizontal([noteInset, displayNote], spacing: 0)
        let rememberPosition = SettingsForm.vertical([rememberButton, noteRow], spacing: 2)
        rememberPosition.edgeInsets = .init(top: 6, left: 0, bottom: 8, right: 0)

        let halfRow = (SettingsForm.rowWidth - 22) / 2
        let horizontalInsetLabel = L10n.text("Отступ по горизонтали")
        let verticalInsetLabel = L10n.text("Отступ по вертикали")
        configurePointField(horizontalInsetField, label: horizontalInsetLabel, value: placement.horizontalInset)
        configurePointField(verticalInsetField, label: verticalInsetLabel, value: placement.verticalInset)
        let insetPair = SettingsForm.horizontal([
            pointControl(title: horizontalInsetLabel, field: horizontalInsetField, width: halfRow),
            pointControl(title: verticalInsetLabel, field: verticalInsetField, width: halfRow)
        ], spacing: 22)

        configurePointField(widthField, label: L10n.text("Ширина в пунктах"), value: placement.size.width)
        configurePointField(heightField, label: L10n.text("Высота в пунктах"), value: placement.size.height)
        let width = pointControl(title: L10n.text("Ширина"), field: widthField, width: halfRow)
        let height = pointControl(title: L10n.text("Высота"), field: heightField, width: halfRow)
        let sizePair = SettingsForm.horizontal([width, height], spacing: 22)
        rememberSizeButton.target = self
        rememberSizeButton.action = #selector(changeRememberSize)
        rememberSizeButton.state = placement.rememberSize ? .on : .off
        rememberCurrentSizeButton.target = self
        rememberCurrentSizeButton.action = #selector(rememberCurrentSize)
        rememberCurrentSizeButton.bezelStyle = .rounded
        rememberCurrentSizeButton.isEnabled = false

        resetMenu.target = self
        resetMenu.action = #selector(saveReset)
        SettingsForm.popup(resetMenu)
        for minutes in resetOptions {
            resetMenu.addItem(withTitle: minutes == 0 ? L10n.text("Никогда") : L10n.text("Через %ld минут", minutes))
            resetMenu.lastItem?.tag = minutes
        }
        resetMenu.selectItem(withTag: defaults.integer(forKey: "resetMinutes"))
        let chatTitle = L10n.text("Открывать новый чат после скрытия")
        resetMenu.setAccessibilityLabel(chatTitle)
        let chat = SettingsForm.vertical([
            SettingsForm.row(SettingsForm.label(chatTitle, weight: .medium), resetMenu),
            SettingsForm.note(L10n.text("При следующем открытии. Черновики и ответы в процессе сохраняются."))
        ], spacing: 0)
        chat.edgeInsets = .init(top: 0, left: 0, bottom: 8, right: 0)

        confirmInstanceCloseButton.target = self
        confirmInstanceCloseButton.action = #selector(changeInstanceCloseConfirmation)
        updateInstanceCloseConfirmation()

        return SettingsForm.pane([
            SettingsForm.section(L10n.text("Размещение"), [
                SettingsForm.labeled(L10n.text("Панель кнопок"), control: controls),
                SettingsForm.labeled(L10n.text("Экран"), control: screenMenu),
                SettingsForm.labeled(L10n.text("Положение"), control: anchorMenu),
                insetPair,
                SettingsForm.row(rememberPosition)
            ]),
            SettingsForm.section(L10n.text("Размер"), [
                sizePair, SettingsForm.row(rememberSizeButton, rememberCurrentSizeButton, height: 37)
            ]),
            SettingsForm.section(L10n.text("Анимация окна"), makeAnimationRows()),
            SettingsForm.section(L10n.text("Чат"), [chat, SettingsForm.row(confirmInstanceCloseButton)])
        ])
    }

    private func pointControl(title: String, field: NSTextField, width: CGFloat) -> NSView {
        let units = SettingsForm.label(L10n.text("пт"), size: 12)
        units.textColor = .secondaryLabelColor
        return SettingsForm.row(SettingsForm.label(title, weight: .medium),
                                SettingsForm.horizontal([field, units], spacing: 6), width: width, height: 36)
    }

    private func makeAnimationRows() -> [NSView] {
        let effectMenu = NSPopUpButton()
        SettingsForm.popup(effectMenu)
        let styles = PanelAnimationStyle.allCases
        effectMenu.addItems(withTitles: styles.map(\.title))
        effectMenu.selectItem(at: styles.firstIndex(of: animationSettings.style) ?? 0)
        effectMenu.target = self
        effectMenu.action = #selector(changeAnimationStyle(_:))

        let directionLabel = L10n.text("Направление")
        SettingsForm.popup(animationDirectionMenu)
        animationDirectionMenu.setAccessibilityLabel(directionLabel)
        animationDirectionMenu.target = self
        animationDirectionMenu.action = #selector(changeAnimationDirection(_:))
        let directionText = SettingsForm.vertical([
            SettingsForm.label(directionLabel, weight: .medium), directionNote
        ], spacing: 2)
        directionText.edgeInsets = .init(top: 6, left: 0, bottom: 6, right: 0)
        updateAnimationDirections()

        let units = L10n.text("мс")
        let range = PanelAnimationTiming.durationRange
        let durations = animationDurations.map { control -> NSView in
            let label = "\(control.label) (\(units))"
            control.slider.minValue = Double(range.lowerBound)
            control.slider.maxValue = Double(range.upperBound)
            control.slider.isContinuous = true
            control.slider.setAccessibilityLabel(label)
            control.slider.target = self
            control.slider.action = #selector(changeAnimationDuration(_:))
            control.slider.widthAnchor.constraint(equalToConstant: 152).isActive = true
            configurePointField(control.field, label: label, value: 0, width: 50)
            displayAnimationDuration(animationSettings.timing[keyPath: control.timing], in: control)
            let unitLabel = SettingsForm.label(units, size: 12)
            unitLabel.textColor = .secondaryLabelColor
            return SettingsForm.row(SettingsForm.label(control.label),
                                    SettingsForm.horizontal([control.slider, control.field, unitLabel]))
        }
        motionNote.stringValue = L10n.text("В macOS включено «Уменьшение движения». Показ и скрытие без анимации.")
        let motion = SettingsForm.vertical([motionNote])
        motion.edgeInsets = .init(top: 7, left: 0, bottom: 8, right: 0)
        let finalDuration = SettingsForm.vertical([durations[1], motion], spacing: 0)
        motionRow = motion
        updateReduceMotion()
        return [SettingsForm.labeled(L10n.text("Эффект"), control: effectMenu),
                SettingsForm.row(directionText, animationDirectionMenu), durations[0], finalDuration]
    }

    @objc private func changeAnimationStyle(_ sender: NSPopUpButton) {
        let choices = PanelAnimationStyle.allCases
        let index = sender.indexOfSelectedItem
        guard choices.indices.contains(index), choices[index] != animationSettings.style else { return }
        finishFieldEditing()
        animationSettings.style = choices[index]
        updateAnimationDirections()
        updateAnimationDurations()
        onAnimationChange(animationSettings)
        layoutPane()
    }

    private func updateAnimationDirections() {
        let directions = animationSettings.style.availableDirections
        animationDirectionMenu.removeAllItems()
        directionNote.isHidden = !directions.isEmpty
        animationDirectionMenu.isEnabled = !directions.isEmpty
        if directions.isEmpty {
            directionNote.stringValue = animationSettings.style == .spring
                ? L10n.text("У «Пружины» нет направления.")
                : L10n.text("Для этого эффекта направление не задаётся.")
            animationDirectionMenu.addItem(withTitle: L10n.text("Недоступно"))
            animationDirectionMenu.setAccessibilityHelp(directionNote.stringValue)
        } else {
            animationDirectionMenu.setAccessibilityHelp(nil)
            animationDirectionMenu.addItems(withTitles: directions.map(\.title))
            if let index = directions.firstIndex(of: animationSettings.direction) {
                animationDirectionMenu.selectItem(at: index)
            }
        }
    }

    @objc private func changeAnimationDirection(_ sender: NSPopUpButton) {
        let directions = animationSettings.style.availableDirections
        let index = sender.indexOfSelectedItem
        guard directions.indices.contains(index), directions[index] != animationSettings.direction else { return }
        finishFieldEditing()
        animationSettings.direction = directions[index]
        updateAnimationDurations()
        onAnimationChange(animationSettings)
    }

    private func updateAnimationDurations() {
        let timing = animationSettings.timing
        for control in animationDurations {
            displayAnimationDuration(timing[keyPath: control.timing], in: control)
        }
    }

    @objc private func changeAnimationDuration(_ sender: NSSlider) {
        guard let control = animationDurations.first(where: { $0.slider === sender }) else { return }
        let value = Int(sender.doubleValue.rounded())
        finishFieldEditing()
        saveAnimationDuration(value, for: control)
    }

    private func saveAnimationDuration(_ input: Int?, for control: AnimationDurationControl) {
        let previous = animationSettings.timing[keyPath: control.timing]
        let range = PanelAnimationTiming.durationRange
        let value = min(max(input ?? previous, range.lowerBound), range.upperBound)
        displayAnimationDuration(value, in: control)
        guard value != previous else { return }
        animationSettings.timing[keyPath: control.timing] = value
        onAnimationChange(animationSettings)
    }

    private func displayAnimationDuration(_ value: Int, in control: AnimationDurationControl) {
        control.slider.integerValue = value
        control.field.integerValue = value
    }

    @objc private func changeControlsPlacement(_ sender: NSSegmentedControl) {
        let choices = PanelControlsPlacement.allCases
        let index = sender.selectedSegment
        guard choices.indices.contains(index), choices[index] != controlsPlacement else { return }
        controlsPlacement = choices[index]
        onControlsPlacementChange(controlsPlacement)
    }

    private func updateReduceMotion() {
        motionRow?.isHidden = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if selectedPane == .window { layoutPane() }
    }

    private func configurePointField(_ field: NSTextField, label: String, value: CGFloat, width: CGFloat = 64) {
        field.delegate = self
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        field.setAccessibilityLabel(label)
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        displayPoints(value, in: field)
    }

    private func displayPoints(_ value: CGFloat, in field: NSTextField) {
        field.stringValue = String(format: "%.0f", value)
    }

    func updatePlacement(_ placement: WindowPlacementSettings) {
        let screenChanged = self.placement.screen != placement.screen
        self.placement = placement
        if screenChanged { updateDisplays(displays) }
        if let index = WindowPlacementSettings.Anchor.allCases.firstIndex(of: placement.anchor) {
            anchorMenu.selectItem(at: index)
        }
        rememberButton.state = placement.rememberPosition ? .on : .off
        rememberSizeButton.state = placement.rememberSize ? .on : .off
        let fields = [
            (widthField, placement.size.width),
            (heightField, placement.size.height),
            (horizontalInsetField, placement.horizontalInset),
            (verticalInsetField, placement.verticalInset)
        ]
        for (field, value) in fields where field.currentEditor() == nil {
            displayPoints(value, in: field)
        }
        updatePlacementNote()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if let control = animationDurations.first(where: { $0.field === field }) {
            saveAnimationDuration(Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)), for: control)
            return
        }
        let key: WritableKeyPath<WindowPlacementSettings, CGFloat>
        let limits: ClosedRange<CGFloat>
        switch field {
        case widthField:
            key = \.size.width
            limits = WindowPlacement.minimumSize.width ... .greatestFiniteMagnitude
        case heightField:
            key = \.size.height
            limits = WindowPlacement.minimumSize.height ... .greatestFiniteMagnitude
        case horizontalInsetField:
            key = \.horizontalInset
            limits = WindowPlacementSettings.insetRange
        case verticalInsetField:
            key = \.verticalInset
            limits = WindowPlacementSettings.insetRange
        default:
            return
        }
        let oldValue = placement[keyPath: key]
        guard let value = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            displayPoints(oldValue, in: field)
            return
        }
        let validated = min(max(CGFloat(value), limits.lowerBound), limits.upperBound)
        displayPoints(validated, in: field)
        guard validated != oldValue.rounded() else { return }
        placement[keyPath: key] = validated
        onPlacementChange(placement)
    }

    @objc private func changeRememberSize() {
        placement.rememberSize = rememberSizeButton.state == .on
        onPlacementChange(placement)
    }

    func setCanRememberCurrentSize(_ enabled: Bool) {
        rememberCurrentSizeButton.isEnabled = enabled
    }

    @objc private func rememberCurrentSize() {
        finishFieldEditing()
        onRememberCurrentSize()
    }

    private func finishFieldEditing() {
        let fields = [widthField, heightField, horizontalInsetField, verticalInsetField] + animationDurations.map(\.field)
        if fields.contains(where: { $0.currentEditor() != nil }) {
            window?.makeFirstResponder(nil)
        }
    }

    func updateDisplays(_ displays: [WindowDisplay]) {
        self.displays = displays
        screenMenu.removeAllItems()
        screenMenu.addItem(withTitle: L10n.text("Экран с курсором"))
        screenMenu.lastItem?.tag = 0
        if !displays.isEmpty { screenMenu.menu?.addItem(.separator()) }
        for (index, display) in displays.enumerated() {
            let item = NSMenuItem(title: display.name, action: nil, keyEquivalent: "")
            item.tag = index + 1
            screenMenu.menu?.addItem(item)
        }

        switch placement.screen {
        case .cursor:
            screenMenu.selectItem(withTag: 0)
        case .display(let id, let name):
            if let index = displays.firstIndex(where: { $0.id == id }) {
                screenMenu.selectItem(withTag: index + 1)
            } else {
                screenMenu.addItem(withTitle: L10n.text("%@ (отключён)", name))
                screenMenu.lastItem?.tag = -1
                screenMenu.selectItem(withTag: -1)
            }
        }
        updatePlacementNote()
    }

    private func updatePlacementNote() {
        if case .display(let id, _) = placement.screen, !displays.contains(where: { $0.id == id }) {
            displayNote.stringValue = L10n.text("Пока выбранный экран отключён, окно открывается на экране с курсором.")
        } else if placement.rememberPosition {
            displayNote.stringValue = L10n.text("Положение из списка используется, пока у экрана нет запомненной позиции.")
        } else {
            displayNote.stringValue = L10n.text("Выбранное положение применяется при следующем открытии окна.")
        }
        if selectedPane == .window { layoutPane() }
    }

    @objc private func changeScreen() {
        let tag = screenMenu.selectedTag()
        if tag == 0 {
            placement.screen = .cursor
        } else if displays.indices.contains(tag - 1) {
            let display = displays[tag - 1]
            placement.screen = .display(id: display.id, name: display.name)
        } else {
            return
        }
        updatePlacementNote()
        onPlacementChange(placement)
    }

    @objc private func changeAnchor() {
        let anchors = WindowPlacementSettings.Anchor.allCases
        let index = anchorMenu.indexOfSelectedItem
        guard anchors.indices.contains(index) else { return }
        placement.anchor = anchors[index]
        onPlacementChange(placement)
    }

    @objc private func changeRememberPosition() {
        placement.rememberPosition = rememberButton.state == .on
        updatePlacementNote()
        onPlacementChange(placement)
    }

    private func showPane(_ destination: Pane) {
        if destination == .pageScripts {
            panes[destination] = makePageScriptsPane()
        }
        guard let window, let content = panes[destination] else { return }
        finishFieldEditing()
        finishShortcutRecording()
        selectedPane = destination
        copyVersionFeedback.isHidden = true
        defaults.set(destination.rawValue, forKey: "settingsPane")
        window.title = L10n.text("%@ — Companion Chat", destination.title)
        window.toolbar?.selectedItemIdentifier = destination.identifier

        let document = SettingsDocument()
        document.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            content.topAnchor.constraint(equalTo: document.topAnchor)
        ])
        scrollView.documentView = document
        layoutPane()
        window.recalculateKeyViewLoop()
        if destination == .general { updateLaunchAtLogin() }
    }

    private func layoutPane(anchor: NSRect? = nil) {
        guard !isLayingOut, let window, let content = panes[selectedPane],
              let document = scrollView.documentView else { return }
        isLayingOut = true
        defer { isLayingOut = false }

        let previous = anchor ?? window.frame
        let screen = (anchor.flatMap { frame in
            NSScreen.screens.first { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }
        } ?? window.screen ?? NSScreen.main)?.visibleFrame
        let height = ceil(content.fittingSize.height)
        let size = NSSize(width: SettingsForm.width, height: height)
        document.setFrameSize(size)
        let fittingFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        let top = min(previous.maxY, screen?.maxY ?? previous.maxY)
        let frameHeight = min(fittingFrame.height, screen?.height ?? fittingFrame.height)
        let y = max(top - frameHeight, screen?.minY ?? top - frameHeight)
        let minX = screen?.minX ?? previous.minX
        let maxX = max(minX, (screen?.maxX ?? previous.maxX) - fittingFrame.width)
        let x = min(max(previous.minX, minX), maxX)
        let nextFrame = NSRect(x: x, y: y, width: fittingFrame.width, height: frameHeight)
        scrollView.hasVerticalScroller = frameHeight < fittingFrame.height
        if window.frame != nextFrame { window.setFrame(nextFrame, display: true) }
    }

    func restoreAfterLanguageChange(from frame: NSRect?) {
        layoutPane(anchor: frame)
        if selectedPane == .general { focus(languageMenu) }
    }

    override func showWindow(_ sender: Any?) {
        updateLaunchAtLogin()
        updateReduceMotion()
        updateSelectionPermission()
        layoutPane()
        super.showWindow(sender)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        updateLaunchAtLogin()
        updateInstanceCloseConfirmation()
        updateSelectionPermission()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        layoutPane()
    }

    private func updateLaunchAtLogin() {
        if isUpdatingLaunchAtLogin { return }
        launchAtLoginStatus = LaunchAtLogin.status
        let needsApproval = launchAtLoginStatus == .requiresApproval
        launchAtLoginButton.allowsMixedState = needsApproval
        launchAtLoginButton.state = needsApproval ? .mixed : (launchAtLoginStatus == .enabled ? .on : .off)
        let explanation = L10n.text("Подтвердите автозапуск Companion Chat в Системных настройках.")
        launchAtLoginButton.toolTip = needsApproval ? explanation : nil
        launchAtLoginButton.setAccessibilityHelp(launchAtLoginButton.toolTip)
        launchAtLoginButton.isEnabled = launchAtLoginStatus != .unavailable
        let resize = loginNote.isHidden == needsApproval
        loginNote.stringValue = L10n.text("Требуется подтверждение") + ". " + explanation
        loginNote.isHidden = !needsApproval
        if resize && selectedPane == .general { layoutPane() }
    }

    @objc private func changeLaunchAtLogin() {
        guard !isUpdatingLaunchAtLogin else { return }
        let enabled = launchAtLoginStatus != .requiresApproval && launchAtLoginButton.state == .on
        isUpdatingLaunchAtLogin = true
        launchAtLoginButton.isEnabled = false

        Task { [weak self] in
            guard let self else { return }
            var failure: Error?
            do {
                try await LaunchAtLogin.setEnabled(enabled)
            } catch {
                failure = error
            }
            isUpdatingLaunchAtLogin = false
            updateLaunchAtLogin()
            if let failure, let window, window.isVisible {
                let alert = NSAlert(error: failure)
                alert.messageText = L10n.text("Не удалось изменить автозапуск")
                alert.informativeText = failure.localizedDescription
                _ = await alert.beginSheetModal(for: window)
            }
        }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        Pane.allCases.map(\.identifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let pane = Pane(rawValue: itemIdentifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = pane.title
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
        item.target = self
        item.action = #selector(selectPane(_:))
        return item
    }

    @objc private func selectPane(_ sender: NSToolbarItem) {
        if let pane = Pane(rawValue: sender.itemIdentifier.rawValue), pane != selectedPane {
            showPane(pane)
        }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    var interceptRegisteredShortcut: ((NSEvent) -> Bool)?

    func updateGlobalShortcuts(_ shortcut: Shortcut, codex: Shortcut, error: String?, codexError: String?) {
        shortcutRows[0].shortcut = shortcut
        shortcutRows[0].registrationError = error
        shortcutRows[1].shortcut = codex
        shortcutRows[1].registrationError = codexError
        refreshShortcutRows()
    }

    func showShortcuts() {
        if selectedPane != .shortcuts { showPane(.shortcuts) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        focus(shortcutRows[0].record)
    }

    func showAbout() {
        if selectedPane != .about { showPane(.about) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func focus(_ view: NSView) {
        window?.makeFirstResponder(view)
        view.scrollToVisible(view.bounds)
    }

    private func refreshShortcutRows() {
        updateShortcutRows()
        if selectedPane == .shortcuts { layoutPane() }
    }

    private func updateShortcutRows() {
        for row in shortcutRows {
            let recording = recordingRow === row
            row.record.title = recording ? L10n.text("Нажмите сочетание") : row.shortcut.displayName
            row.record.contentTintColor = recording ? .controlAccentColor : nil
            row.record.setAccessibilityLabel(recording
                ? L10n.text("Нажмите сочетание")
                : L10n.text("Изменить сочетание «%@»", row.title))
            row.record.setAccessibilityValue(row.shortcut.spokenName)
            row.reset.isHidden = recording
            row.reset.isEnabled = !row.shortcut.conflicts(with: row.defaultShortcut) || row.registrationError != nil
            row.cancel.isHidden = !recording

            if recording {
                row.notice.display(
                    L10n.text("Удерживайте ⌃, ⌥ или ⌘ и нажмите клавишу."),
                    detail: L10n.text("Сейчас %@. Esc — отменить запись.", row.shortcut.displayName), isError: false
                )
            } else if let message = row.error ?? row.registrationError {
                row.notice.display(message, detail: row.errorDetail, isError: true)
            } else {
                row.notice.isHidden = true
            }
        }
        window?.recalculateKeyViewLoop()
    }

    @objc private func beginRecording(_ sender: NSButton) {
        let row = shortcutRows[sender.tag]
        if recordingRow === row { return }
        finishShortcutRecording()
        row.error = nil
        row.errorDetail = nil
        recordingRow = row
        refreshShortcutRows()
        focus(row.record)
        announce(L10n.text("Нажмите сочетание") + ". " + L10n.text(
            "Сейчас %@. Esc — отменить запись.", row.shortcut.spokenName
        ))

        captureMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, isRecordingShortcut else { return event }
            guard !event.isARepeat else { return nil }
            let modifiers = event.modifierFlags.intersection([.control, .option, .command, .shift])
            if event.keyCode == kVK_Escape {
                cancelShortcutRecording()
                return nil
            }
            if event.keyCode == kVK_Tab && modifiers.subtracting(.shift).isEmpty {
                if window?.firstResponder === row.record && !modifiers.contains(.shift) {
                    focus(row.cancel)
                    return nil
                }
                if window?.firstResponder === row.cancel && modifiers.contains(.shift) {
                    focus(row.record)
                    return nil
                }
                return event
            }
            if window?.firstResponder === row.cancel && modifiers.isEmpty &&
                (event.keyCode == kVK_Space || event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter) {
                cancelShortcutRecording()
                return nil
            }
            if interceptRegisteredShortcut?(event) == true { return nil }
            if let shortcut = Shortcut(event: event) {
                saveShortcutChange(row, candidate: shortcut)
            }
            return nil
        }
    }

    @discardableResult
    func captureRegisteredShortcut(_ shortcut: Shortcut) -> Bool {
        guard isRecordingShortcut, let row = recordingRow else { return false }
        saveShortcutChange(row, candidate: shortcut)
        return true
    }

    @objc private func cancelShortcutRecording() {
        guard let row = recordingRow else { return }
        finishShortcutRecording()
        focus(row.record)
        announce(L10n.text("Запись сочетания отменена"))
    }

    private func finishShortcutRecording(refresh: Bool = true) {
        guard recordingRow != nil else { return }
        recordingRow = nil
        if let captureMonitor {
            NSEvent.removeMonitor(captureMonitor)
            self.captureMonitor = nil
        }
        if refresh { refreshShortcutRows() }
    }

    @objc private func resetShortcut(_ sender: NSButton) {
        saveShortcutChange(shortcutRows[sender.tag], candidate: nil)
    }

    private func saveShortcutChange(_ row: ShortcutRow, candidate: Shortcut?) {
        finishShortcutRecording(refresh: false)
        let requested = candidate ?? row.defaultShortcut
        row.error = nil
        row.errorDetail = nil
        let result: String
        do {
            switch row.command {
            case .chat:
                try onShortcut(requested)
                row.shortcut = requested
            case .codex:
                try onCodexShortcut(requested)
                row.shortcut = requested
            case .local(let index):
                row.shortcut = try onLocalShortcut(index, candidate)
            }
            row.registrationError = nil
            for binding in shortcutRows {
                binding.error = nil
                binding.errorDetail = nil
            }
            result = L10n.text("Назначено %@", row.shortcut.spokenName)
        } catch {
            row.error = error.localizedDescription
            if row.registrationError == nil {
                row.errorDetail = L10n.text("Сохранено %@. Выберите другое сочетание.", row.shortcut.displayName)
                result = error.localizedDescription + " " + L10n.text(
                    "Сохранено %@. Выберите другое сочетание.", row.shortcut.spokenName
                )
            } else {
                result = error.localizedDescription
            }
        }
        refreshShortcutRows()
        focus(row.record)
        announce(result)
    }

    private func announce(_ text: String) {
        guard window?.isVisible == true else { return }
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
    }

    func windowDidResignKey(_ notification: Notification) {
        finishFieldEditing()
        finishShortcutRecording()
    }

    func windowWillClose(_ notification: Notification) {
        finishFieldEditing()
        finishShortcutRecording()
    }

    @objc private func saveReset() {
        defaults.set(resetMenu.selectedTag(), forKey: "resetMinutes")
    }

    private func updateInstanceCloseConfirmation() {
        confirmInstanceCloseButton.state = defaults.bool(forKey: "suppressInstanceCloseConfirmation") ? .off : .on
    }

    @objc private func changeInstanceCloseConfirmation() {
        defaults.set(confirmInstanceCloseButton.state == .off, forKey: "suppressInstanceCloseConfirmation")
    }
}
