import AppKit

@MainActor
final class CompanionPanelContent: NSView {
    static let railWidth: CGFloat = 36
    private static let toolbarHeight: CGFloat = 36

    private let rail = DragRail()
    private let separator = NSView()
    private let actionDivider = NSView()
    private let controls = NSStackView()
    private let windowControls = NSStackView()
    private let quickActions = NSStackView()
    private let trailingControls = NSStackView()
    private let content = NSStackView()
    private var webView: NSView?
    private var webWidthConstraint: NSLayoutConstraint?
    private let expandButton: RailButton
    private let closeButton: RailButton
    private let newChatButton: RailButton
    private let openInChatGPTButton: RailButton
    private let copyConversationLinkButton: RailButton
    private weak var openInChatGPTTarget: AnyObject?
    private let openInChatGPTAction: Selector?
    private weak var openInBrowserTarget: AnyObject?
    private let openInBrowserAction: Selector?
    private let browserContextMenu: NSMenu?
    private let switchModeButton: RailButton
    private let moreButton: RailButton
    private let moreMenu: NSMenu?
    private var sideConstraints: [NSLayoutConstraint] = []
    private var topConstraints: [NSLayoutConstraint] = []
    private var controlsPlacement: PanelControlsPlacement?
    private var composerBackgroundColor: NSColor?
    private var composerForegroundColor: NSColor?
    private var expanded = false
    private var closeShortcut: String?
    private var expandShortcut: String?
    private var newChatShortcut: String?

    init(
        webView: NSView, noticeBar: NSView,
        closeTarget: AnyObject?, closeAction: Selector?,
        expandTarget: AnyObject?, expandAction: Selector?,
        newChatTarget: AnyObject? = nil, newChatAction: Selector? = nil,
        openInChatGPTTarget: AnyObject? = nil, openInChatGPTAction: Selector? = nil,
        openInBrowserTarget: AnyObject? = nil, openInBrowserAction: Selector? = nil,
        panelActionTarget: AnyObject, copyConversationLinkAction: Selector, switchModeAction: Selector,
        moreMenu: NSMenu? = nil,
        controlsPlacement: PanelControlsPlacement = .side
    ) {
        closeButton = Self.makeButton(target: closeTarget, action: closeAction)
        expandButton = Self.makeButton(target: expandTarget, action: expandAction)
        newChatButton = Self.makeButton(target: newChatTarget, action: newChatAction)
        openInChatGPTButton = Self.makeButton(target: openInChatGPTTarget, action: openInChatGPTAction)
        copyConversationLinkButton = Self.makeButton(target: panelActionTarget, action: copyConversationLinkAction)
        switchModeButton = Self.makeButton(target: panelActionTarget, action: switchModeAction)
        self.openInChatGPTTarget = openInChatGPTTarget
        self.openInChatGPTAction = openInChatGPTAction
        self.openInBrowserTarget = openInBrowserTarget
        self.openInBrowserAction = openInBrowserAction
        if let openInBrowserAction {
            let menu = NSMenu()
            let item = NSMenuItem(title: L10n.text("Открыть в браузере"), action: openInBrowserAction, keyEquivalent: "")
            item.target = openInBrowserTarget
            menu.addItem(item)
            browserContextMenu = menu
        } else {
            browserContextMenu = nil
        }
        moreButton = Self.makeButton(target: nil, action: nil)
        self.moreMenu = moreMenu
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        rail.wantsLayer = true
        separator.wantsLayer = true
        actionDivider.wantsLayer = true

        newChatButton.isHidden = newChatAction == nil
        moreButton.isHidden = moreMenu == nil
        moreButton.target = self
        moreButton.action = #selector(showMoreMenu(_:))

        windowControls.spacing = 4
        windowControls.addArrangedSubview(closeButton)
        windowControls.addArrangedSubview(expandButton)
        quickActions.spacing = 4
        quickActions.addArrangedSubview(newChatButton)
        quickActions.addArrangedSubview(openInChatGPTButton)
        quickActions.addArrangedSubview(copyConversationLinkButton)

        trailingControls.spacing = 4
        trailingControls.addArrangedSubview(switchModeButton)
        trailingControls.addArrangedSubview(moreButton)

        controls.spacing = 7
        controls.addArrangedSubview(windowControls)
        controls.addArrangedSubview(actionDivider)
        controls.addArrangedSubview(quickActions)
        controls.translatesAutoresizingMaskIntoConstraints = false
        trailingControls.translatesAutoresizingMaskIntoConstraints = false
        rail.translatesAutoresizingMaskIntoConstraints = false
        separator.translatesAutoresizingMaskIntoConstraints = false
        rail.addSubview(controls)
        rail.addSubview(trailingControls)
        rail.addSubview(separator)

        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 0
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addArrangedSubview(noticeBar)
        addSubview(rail)
        addSubview(content)
        setWebView(webView)

        NSLayoutConstraint.activate([
            rail.leadingAnchor.constraint(equalTo: leadingAnchor),
            rail.topAnchor.constraint(equalTo: topAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            noticeBar.widthAnchor.constraint(equalTo: content.widthAnchor)
        ])

        sideConstraints = [
            rail.bottomAnchor.constraint(equalTo: bottomAnchor),
            rail.widthAnchor.constraint(equalToConstant: Self.railWidth),
            controls.centerXAnchor.constraint(equalTo: rail.centerXAnchor),
            controls.topAnchor.constraint(equalTo: rail.topAnchor, constant: 8),
            trailingControls.centerXAnchor.constraint(equalTo: rail.centerXAnchor),
            trailingControls.bottomAnchor.constraint(equalTo: rail.bottomAnchor, constant: -8),
            separator.trailingAnchor.constraint(equalTo: rail.trailingAnchor),
            separator.topAnchor.constraint(equalTo: rail.topAnchor),
            separator.bottomAnchor.constraint(equalTo: rail.bottomAnchor),
            separator.widthAnchor.constraint(equalToConstant: 1),
            actionDivider.widthAnchor.constraint(equalToConstant: 14),
            actionDivider.heightAnchor.constraint(equalToConstant: 1),
            content.leadingAnchor.constraint(equalTo: rail.trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor)
        ]
        topConstraints = [
            rail.trailingAnchor.constraint(equalTo: trailingAnchor),
            rail.heightAnchor.constraint(equalToConstant: Self.toolbarHeight),
            controls.leadingAnchor.constraint(equalTo: rail.leadingAnchor, constant: 8),
            controls.centerYAnchor.constraint(equalTo: rail.centerYAnchor),
            trailingControls.trailingAnchor.constraint(equalTo: rail.trailingAnchor, constant: -8),
            trailingControls.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            separator.leadingAnchor.constraint(equalTo: rail.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: rail.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: rail.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),
            actionDivider.widthAnchor.constraint(equalToConstant: 1),
            actionDivider.heightAnchor.constraint(equalToConstant: 14),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.topAnchor.constraint(equalTo: rail.bottomAnchor)
        ]
        setControlsPlacement(controlsPlacement)

        configure(closeButton, symbol: "xmark", label: L10n.text("Скрыть окно"), shortcut: closeShortcut)
        configure(
            newChatButton, symbol: "square.and.pencil", pointSize: 11, weight: .regular,
            label: L10n.text("Новый чат"), shortcut: newChatShortcut
        )
        configure(copyConversationLinkButton, symbol: "link", label: L10n.text("Скопировать ссылку на разговор"))
        configure(moreButton, symbol: "ellipsis", label: L10n.text("Ещё"))
        setExpanded(false)
        setNativeChatGPT(icon: nil, canOpenConversation: false)
        updateColors()
    }

    required init?(coder: NSCoder) { nil }

    func setWebView(_ webView: NSView) {
        guard self.webView !== webView else { return }
        webWidthConstraint?.isActive = false
        if let current = self.webView {
            content.removeArrangedSubview(current)
            current.removeFromSuperview()
        }
        self.webView = webView
        content.addArrangedSubview(webView)
        let widthConstraint = webView.widthAnchor.constraint(equalTo: content.widthAnchor)
        widthConstraint.isActive = true
        webWidthConstraint = widthConstraint
    }

    func setControlsPlacement(_ placement: PanelControlsPlacement) {
        guard controlsPlacement != placement else { return }
        if let controlsPlacement {
            NSLayoutConstraint.deactivate(controlsPlacement == .side ? sideConstraints : topConstraints)
        }
        controlsPlacement = placement

        let isSide = placement == .side
        for stack in [controls, windowControls, quickActions, trailingControls] {
            stack.orientation = isSide ? .vertical : .horizontal
            stack.alignment = isSide ? .centerX : .centerY
        }
        NSLayoutConstraint.activate(isSide ? sideConstraints : topConstraints)
    }

    func setExpanded(_ expanded: Bool) {
        self.expanded = expanded
        configure(
            expandButton,
            symbol: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
            label: expanded ? L10n.text("Восстановить размер окна") : L10n.text("Развернуть окно"),
            shortcut: expandShortcut
        )
    }

    func setCodexMode(_ isCodex: Bool) {
        configure(
            switchModeButton,
            symbol: isCodex ? "bubble.left" : "chevron.left.forwardslash.chevron.right",
            label: isCodex ? L10n.text("Переключиться в ChatGPT") : L10n.text("Переключиться в Codex")
        )
    }

    func setNativeChatGPT(icon: NSImage?, canOpenConversation: Bool) {
        let button = openInChatGPTButton
        if let image = icon?.copy() as? NSImage, let openInChatGPTAction {
            image.size = NSSize(width: 16, height: 16)
            button.image = image
            button.target = openInChatGPTTarget
            button.action = openInChatGPTAction
            button.menu = canOpenConversation ? browserContextMenu : nil
            applyHint(L10n.text("Открыть в ChatGPT"), to: button)
        } else {
            button.target = openInBrowserAction == nil ? openInChatGPTTarget : openInBrowserTarget
            button.action = openInBrowserAction ?? openInChatGPTAction
            button.menu = nil
            configure(button, symbol: "globe", label: L10n.text("Открыть в браузере"))
        }
        button.isHidden = button.action == nil
        button.isEnabled = canOpenConversation && !button.isHidden
        if !button.isEnabled { button.layer?.backgroundColor = nil }
        copyConversationLinkButton.isEnabled = canOpenConversation
        if !canOpenConversation { copyConversationLinkButton.layer?.backgroundColor = nil }
    }

    func setShortcutHints(close: String?, expand: String?, newChat: String?) {
        closeShortcut = close
        expandShortcut = expand
        newChatShortcut = newChat
        applyHint(L10n.text("Скрыть окно"), shortcut: closeShortcut, to: closeButton)
        applyHint(L10n.text("Новый чат"), shortcut: newChatShortcut, to: newChatButton)
        setExpanded(expanded)
    }

    @objc private func showMoreMenu(_ sender: NSButton) {
        guard let moreMenu else { return }
        let bounds = sender.bounds
        let origin = controlsPlacement == .top
            ? NSPoint(x: bounds.maxX - moreMenu.size.width, y: bounds.minY - 4)
            : NSPoint(x: bounds.maxX + 4, y: bounds.maxY)
        moreMenu.popUp(positioning: nil, at: origin, in: sender)
    }

    func setComposerAppearance(backgroundColor: NSColor?, foregroundColor: NSColor?) {
        composerBackgroundColor = backgroundColor
        composerForegroundColor = foregroundColor
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let surface = NSColor.windowBackgroundColor
            let railSurface = composerBackgroundColor ?? .textBackgroundColor
            let railForeground = composerForegroundColor ?? .labelColor
            layer?.backgroundColor = surface.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
            rail.layer?.backgroundColor = railSurface.cgColor
            separator.layer?.backgroundColor = railForeground.withAlphaComponent(0.13).cgColor
            actionDivider.layer?.backgroundColor = railForeground.withAlphaComponent(0.20).cgColor
            for button in [closeButton, expandButton, newChatButton, openInChatGPTButton,
                           copyConversationLinkButton, switchModeButton, moreButton] {
                button.contentTintColor = composerForegroundColor ?? .secondaryLabelColor
                button.hoverColor = railForeground.withAlphaComponent(0.10).cgColor
            }
        }
    }

    private static func makeButton(target: AnyObject?, action: Selector?) -> RailButton {
        let button = RailButton(title: "", target: target, action: action)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    private func configure(
        _ button: NSButton, symbol: String, pointSize: CGFloat = 12, weight: NSFont.Weight = .medium,
        label: String, shortcut: String? = nil
    ) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: weight))
        applyHint(label, shortcut: shortcut, to: button)
    }

    private func applyHint(_ label: String, shortcut: String? = nil, to button: NSButton) {
        button.setAccessibilityLabel(label)
        let shortcut = shortcut?.isEmpty == false ? shortcut : nil
        let hint = shortcut.map { "\(label)  \($0)" } ?? label
        button.setAccessibilityHelp(shortcut.map { L10n.text("Сочетание клавиш %@", $0) })
        button.toolTip = hint
    }

    private final class RailButton: NSButton {
        var hoverColor: CGColor? {
            didSet {
                if layer?.backgroundColor != nil { layer?.backgroundColor = hoverColor }
            }
        }
        private var hoverArea: NSTrackingArea?

        override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let hoverArea { removeTrackingArea(hoverArea) }
            let area = NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil
            )
            addTrackingArea(area)
            hoverArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            if isEnabled { layer?.backgroundColor = hoverColor }
        }

        override func mouseExited(with event: NSEvent) {
            layer?.backgroundColor = nil
        }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control), let menu {
                NSMenu.popUpContextMenu(menu, with: event, for: self)
            } else {
                super.mouseDown(with: event)
            }
        }

        override func accessibilityPerformShowMenu() -> Bool {
            guard let menu else { return super.accessibilityPerformShowMenu() }
            menu.popUp(positioning: nil, at: NSPoint(x: bounds.minX, y: bounds.maxY), in: self)
            return true
        }
    }

    private final class DragRail: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
