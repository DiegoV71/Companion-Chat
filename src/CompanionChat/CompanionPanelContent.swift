import AppKit

@MainActor
final class CompanionPanelContent: NSView {
    static let railWidth: CGFloat = 36
    private static let toolbarHeight: CGFloat = 36
    private static let temporaryOpacity: CGFloat = 0.5

    private let rail = DragRail()
    private let actionDivider = NSView()
    private let controls = NSStackView()
    private let windowControls: PanelWindowControls
    private let roleMarker: PanelRoleMarker?
    private let quickActions = NSStackView()
    private let trailingControls = NSStackView()
    private let content = NSStackView()
    private var temporaryBackdrop: NSVisualEffectView?
    private var webView: NSView?
    private var webWidthConstraint: NSLayoutConstraint?
    private var loadingOverlayConstraints: [NSLayoutConstraint] = []
    private var toastView: NSView?
    private let newChatButton: RailButton
    private let switchModeButton: RailButton
    private let newInstanceButton: RailButton
    private let moreButton: RailButton
    private let moreMenu: NSMenu?
    private var sideConstraints: [NSLayoutConstraint] = []
    private var topConstraints: [NSLayoutConstraint] = []
    private var controlsPlacement: PanelControlsPlacement?
    private var pageBackgroundColor: NSColor?
    private var pageForegroundColor: NSColor?

    init(
        webView: NSView, noticeBar: NSView,
        closeTarget: AnyObject?, closeAction: Selector?, minimizeAction: Selector? = nil,
        expandTarget: AnyObject?, expandAction: Selector?,
        newChatTarget: AnyObject? = nil, newChatAction: Selector? = nil,
        panelActionTarget: AnyObject, switchModeAction: Selector,
        newInstanceAction: Selector, temporaryInstanceAction: Selector,
        instanceNumber: Int? = nil,
        instanceName: String? = nil,
        onInstanceNameChange: ((String?) -> Void)? = nil,
        moreMenu: NSMenu? = nil,
        controlsPlacement: PanelControlsPlacement = .side,
        onWindowDrag: ((NSEvent) -> Void)? = nil
    ) {
        windowControls = PanelWindowControls(
            closeTarget: closeTarget, closeAction: closeAction, minimizeAction: minimizeAction ?? closeAction,
            expandTarget: expandTarget, expandAction: expandAction,
            closeLabel: instanceNumber.map { L10n.text("Закрыть дополнительное окно %d", $0) }
                ?? L10n.text("Скрыть окно")
        )
        roleMarker = instanceNumber.map {
            PanelRoleMarker(instanceNumber: $0, name: instanceName, onNameChange: onInstanceNameChange)
        }
        newChatButton = Self.makeButton(target: newChatTarget, action: newChatAction)
        switchModeButton = Self.makeButton(target: panelActionTarget, action: switchModeAction)
        newInstanceButton = Self.makeButton(target: panelActionTarget, action: newInstanceAction)
        newInstanceButton.secondaryAction = temporaryInstanceAction
        moreButton = Self.makeButton(target: nil, action: nil)
        self.moreMenu = moreMenu
        super.init(frame: .zero)
        rail.onWindowDrag = onWindowDrag
        roleMarker?.editingHost = self

        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        rail.wantsLayer = true
        actionDivider.wantsLayer = true

        newChatButton.isHidden = newChatAction == nil
        moreButton.isHidden = moreMenu == nil
        moreButton.target = self
        moreButton.action = #selector(showMoreMenu(_:))

        quickActions.spacing = 4
        quickActions.addArrangedSubview(newChatButton)

        trailingControls.spacing = 4
        trailingControls.addArrangedSubview(newInstanceButton)
        trailingControls.addArrangedSubview(switchModeButton)
        trailingControls.addArrangedSubview(moreButton)

        controls.spacing = 7
        controls.addArrangedSubview(windowControls)
        controls.addArrangedSubview(actionDivider)
        if let roleMarker { controls.addArrangedSubview(roleMarker) }
        controls.addArrangedSubview(quickActions)
        controls.translatesAutoresizingMaskIntoConstraints = false
        trailingControls.translatesAutoresizingMaskIntoConstraints = false
        rail.translatesAutoresizingMaskIntoConstraints = false
        rail.addSubview(controls)
        rail.addSubview(trailingControls)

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
            actionDivider.widthAnchor.constraint(equalToConstant: 1),
            actionDivider.heightAnchor.constraint(equalToConstant: 14),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.topAnchor.constraint(equalTo: rail.bottomAnchor)
        ]
        setControlsPlacement(controlsPlacement)

        configure(
            newChatButton, symbol: "square.and.pencil", pointSize: 11, weight: .regular,
            label: L10n.text("Новый чат")
        )
        configure(newInstanceButton, symbol: "plus.rectangle.on.rectangle", label: L10n.text("New Instance"))
        let hint = L10n.text("Правый клик открывает временный чат")
        newInstanceButton.toolTip = L10n.text("New Instance") + "\n" + hint
        newInstanceButton.setAccessibilityHelp(hint)
        configure(moreButton, symbol: "ellipsis", label: L10n.text("Ещё"))
        setExpanded(false)
        updateColors()
    }

    required init?(coder: NSCoder) { nil }

    func setTemporaryChat(_ enabled: Bool) {
        guard enabled != (temporaryBackdrop != nil) else { return }
        // Keep the blur independent of the window's show/hide animation.
        if enabled {
            let backdrop = NSVisualEffectView(frame: bounds)
            backdrop.autoresizingMask = [.width, .height]
            backdrop.blendingMode = .behindWindow
            backdrop.material = .underWindowBackground
            backdrop.state = .active
            backdrop.setAccessibilityElement(false)
            addSubview(backdrop, positioned: .below, relativeTo: nil)
            temporaryBackdrop = backdrop
        } else {
            temporaryBackdrop?.removeFromSuperview()
            temporaryBackdrop = nil
        }
        content.alphaValue = enabled ? Self.temporaryOpacity : 1
        updateColors()
    }

    func setWebView(_ webView: NSView) {
        guard self.webView !== webView else { return }
        webWidthConstraint?.isActive = false
        NSLayoutConstraint.deactivate(loadingOverlayConstraints)
        loadingOverlayConstraints.removeAll()
        if let current = self.webView {
            (current as? ChatPageContainer)?.loadingOverlay.removeFromSuperview()
            content.removeArrangedSubview(current)
            current.removeFromSuperview()
        }
        self.webView = webView
        content.addArrangedSubview(webView)
        let widthConstraint = webView.widthAnchor.constraint(equalTo: content.widthAnchor)
        widthConstraint.isActive = true
        webWidthConstraint = widthConstraint
        if let page = webView as? ChatPageContainer {
            // Keep the native loader above the entire web container in the window's composition.
            let overlay = page.loadingOverlay
            if let toastView {
                addSubview(overlay, positioned: .below, relativeTo: toastView)
            } else {
                addSubview(overlay, positioned: .above, relativeTo: content)
            }
            loadingOverlayConstraints = [
                overlay.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                overlay.trailingAnchor.constraint(equalTo: page.trailingAnchor),
                overlay.topAnchor.constraint(equalTo: page.topAnchor),
                overlay.bottomAnchor.constraint(equalTo: page.bottomAnchor)
            ]
            NSLayoutConstraint.activate(loadingOverlayConstraints)
        }
    }

    func setToast(_ toast: NSView?) {
        guard toastView !== toast else { return }
        toastView?.removeFromSuperview()
        toastView = toast
        guard let toast else { return }

        toast.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toast, positioned: .above, relativeTo: nil)
        let preferredWidth = toast.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -24)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            toast.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            toast.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            toast.widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            toast.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 12),
            toast.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -12),
            preferredWidth
        ])
    }

    func setControlsPlacement(_ placement: PanelControlsPlacement) {
        guard controlsPlacement != placement else { return }
        if let controlsPlacement {
            NSLayoutConstraint.deactivate(controlsPlacement == .side ? sideConstraints : topConstraints)
        }
        controlsPlacement = placement

        let isSide = placement == .side
        roleMarker?.setSidePlacement(isSide)
        for stack in [controls, windowControls, quickActions, trailingControls] {
            stack.orientation = isSide ? .vertical : .horizontal
            stack.alignment = isSide ? .centerX : .centerY
        }
        NSLayoutConstraint.activate(isSide ? sideConstraints : topConstraints)
    }

    func setExpanded(_ expanded: Bool) {
        windowControls.setExpanded(expanded)
    }

    func commitInstanceRename() {
        roleMarker?.commitRename()
    }

    func cancelInstanceRename() -> Bool {
        roleMarker?.cancelRename() ?? false
    }

    func setCodexMode(_ isCodex: Bool) {
        configure(
            switchModeButton,
            symbol: isCodex ? "bubble.left" : "chevron.left.forwardslash.chevron.right",
            label: isCodex ? L10n.text("Переключиться в ChatGPT") : L10n.text("Переключиться в Codex")
        )
    }

    func setShortcutHints(close: String?, expand: String?, newChat: String?) {
        windowControls.setShortcutHints(close: close, expand: expand)
        applyHint(L10n.text("Новый чат"), shortcut: newChat, to: newChatButton)
    }

    @objc private func showMoreMenu(_ sender: NSButton) {
        guard let moreMenu else { return }
        let bounds = sender.bounds
        let origin = controlsPlacement == .top
            ? NSPoint(x: bounds.maxX - moreMenu.size.width, y: bounds.minY - 4)
            : NSPoint(x: bounds.maxX + 4, y: bounds.maxY)
        moreMenu.popUp(positioning: nil, at: origin, in: sender)
    }

    func setPageColors(backgroundColor: NSColor?, foregroundColor: NSColor?) {
        pageBackgroundColor = backgroundColor
        pageForegroundColor = foregroundColor
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let surface = pageBackgroundColor ?? ChatPageContainer.defaultSurface(in: effectiveAppearance)
            let railForeground = pageForegroundColor ?? .labelColor
            let glass = temporaryBackdrop != nil
            layer?.backgroundColor = glass ? nil : surface.cgColor
            rail.layer?.backgroundColor = glass ? surface.withAlphaComponent(Self.temporaryOpacity).cgColor : nil
            (webView as? ChatPageContainer)?.setSurfaceColor(surface)
            layer?.borderColor = NSColor.separatorColor.cgColor
            actionDivider.layer?.backgroundColor = railForeground.withAlphaComponent(0.20).cgColor
            roleMarker?.setColors(surface: surface, foreground: railForeground)
            for button in [newChatButton, newInstanceButton, switchModeButton, moreButton] {
                button.contentTintColor = pageForegroundColor ?? .secondaryLabelColor
                button.hoverColor = railForeground.withAlphaComponent(0.10).cgColor
            }
        }
    }

    private final class PanelRoleMarker: NSView, NSTextFieldDelegate {
        private final class RenameButton: NSButton {
            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        }

        private let instanceNumber: Int
        private let onNameChange: ((String?) -> Void)?
        private var name: String?
        private let titleLabel = NSTextField(labelWithString: "")
        private let suffixLabel = NSTextField(labelWithString: "")
        private let symbolView = NSImageView()
        private let sideNameLabel = NSTextField(labelWithString: "")
        private let numberLabel = NSTextField(labelWithString: "")
        private let renameButton = RenameButton()
        private let caption = NSStackView()
        private let editor = NSView()
        private let nameField = NSTextField()
        private let editorSuffixLabel = NSTextField(labelWithString: "")
        private var isSide = false
        weak var editingHost: NSView?

        init(instanceNumber: Int, name: String?, onNameChange: ((String?) -> Void)?) {
            self.instanceNumber = instanceNumber
            self.name = name
            self.onNameChange = onNameChange
            super.init(frame: .zero)

            titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
            titleLabel.lineBreakMode = .byTruncatingTail
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 112).isActive = true
            suffixLabel.font = titleLabel.font
            suffixLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            caption.orientation = .horizontal
            caption.alignment = .centerY
            caption.spacing = 4
            caption.addArrangedSubview(titleLabel)
            caption.addArrangedSubview(suffixLabel)
            sideNameLabel.font = .systemFont(ofSize: 10, weight: .medium)
            sideNameLabel.alignment = .center
            sideNameLabel.lineBreakMode = .byTruncatingTail
            numberLabel.font = .monospacedDigitSystemFont(ofSize: 9, weight: .medium)
            numberLabel.alignment = .center
            numberLabel.lineBreakMode = .byTruncatingTail
            symbolView.image = NSImage(
                systemSymbolName: "rectangle.on.rectangle",
                accessibilityDescription: nil
            )?.withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            symbolView.imageScaling = .scaleProportionallyDown

            for view in [titleLabel, suffixLabel, caption, symbolView, sideNameLabel, numberLabel] {
                view.setAccessibilityElement(false)
            }
            let badgeContent = NSStackView(views: [caption, symbolView, sideNameLabel, numberLabel])
            badgeContent.orientation = .vertical
            badgeContent.alignment = .centerX
            badgeContent.spacing = 1
            Self.addPaddedStack(badgeContent, to: self)

            renameButton.isBordered = false
            renameButton.title = ""
            renameButton.target = self
            renameButton.action = #selector(beginRename)
            renameButton.translatesAutoresizingMaskIntoConstraints = false
            addSubview(renameButton, positioned: .above, relativeTo: nil)

            editor.translatesAutoresizingMaskIntoConstraints = false
            nameField.font = titleLabel.font
            nameField.isBordered = false
            nameField.drawsBackground = false
            nameField.focusRingType = .none
            nameField.placeholderString = L10n.text("Имя окна")
            nameField.setAccessibilityLabel(L10n.text("Имя окна"))
            nameField.delegate = self
            editorSuffixLabel.stringValue = "#\(instanceNumber)"
            editorSuffixLabel.font = titleLabel.font
            editorSuffixLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            let editorContent = NSStackView(views: [nameField, editorSuffixLabel])
            editorContent.orientation = .horizontal
            editorContent.alignment = .centerY
            editorContent.spacing = 4
            Self.addPaddedStack(editorContent, to: editor)

            NSLayoutConstraint.activate([
                symbolView.widthAnchor.constraint(equalToConstant: 14),
                symbolView.heightAnchor.constraint(equalToConstant: 12),
                sideNameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 24),
                numberLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 24),
                renameButton.leadingAnchor.constraint(equalTo: leadingAnchor),
                renameButton.trailingAnchor.constraint(equalTo: trailingAnchor),
                renameButton.topAnchor.constraint(equalTo: topAnchor),
                renameButton.bottomAnchor.constraint(equalTo: bottomAnchor),
                editor.widthAnchor.constraint(equalToConstant: 158)
            ])
            updateName()
        }

        required init?(coder: NSCoder) { nil }

        private static func addPaddedStack(_ stack: NSStackView, to background: NSView) {
            background.wantsLayer = true
            background.layer?.cornerRadius = 5
            background.addSubview(stack)
            stack.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 5),
                stack.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -5),
                stack.topAnchor.constraint(equalTo: background.topAnchor, constant: 3),
                stack.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -3)
            ])
        }

        func setSidePlacement(_ isSide: Bool) {
            self.isSide = isSide
            caption.isHidden = isSide
            symbolView.isHidden = !isSide || name != nil
            sideNameLabel.isHidden = !isSide || name == nil
            numberLabel.isHidden = !isSide
        }

        func setColors(surface: NSColor, foreground: NSColor) {
            titleLabel.textColor = foreground
            suffixLabel.textColor = foreground
            sideNameLabel.textColor = foreground
            numberLabel.textColor = foreground
            symbolView.contentTintColor = foreground
            let background = surface.blended(withFraction: 0.10, of: foreground)?.cgColor
            layer?.backgroundColor = background
            editor.layer?.backgroundColor = background
            nameField.textColor = foreground
            editorSuffixLabel.textColor = foreground
        }

        private func updateName() {
            let identifier = "#\(instanceNumber)"
            titleLabel.stringValue = name ?? L10n.text("Доп. %d", instanceNumber)
            suffixLabel.stringValue = identifier
            suffixLabel.isHidden = name == nil
            sideNameLabel.stringValue = name ?? ""
            numberLabel.stringValue = name == nil ? String(instanceNumber) : identifier
            setSidePlacement(isSide)
            let title = name.map { "\($0) \(identifier)" } ?? L10n.text("Дополнительное окно %d", instanceNumber)
            renameButton.toolTip = "\(L10n.text("Переименовать окно")) · \(title)"
            renameButton.setAccessibilityLabel(title)
            renameButton.setAccessibilityHelp(L10n.text("Переименовать окно"))
        }

        @objc private func beginRename() {
            guard editor.superview == nil, let editingHost, let window else { return }
            nameField.stringValue = name ?? ""
            editingHost.addSubview(editor, positioned: .above, relativeTo: nil)
            NSLayoutConstraint.activate([
                editor.leadingAnchor.constraint(equalTo: leadingAnchor),
                editor.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
            alphaValue = 0
            setAccessibilityElement(false)
            renameButton.setAccessibilityElement(false)
            editingHost.layoutSubtreeIfNeeded()
            nameField.selectText(nil)
            if nameField.currentEditor() == nil {
                _ = window.makeFirstResponder(nameField)
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard control === nameField, !textView.hasMarkedText() else { return false }
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                finishRename(with: textView.string, restoreFocus: true)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                return cancelRename()
            default:
                return false
            }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            let fieldEditor = notification.userInfo?["NSFieldEditor"] as? NSTextView
            finishRename(with: fieldEditor?.string ?? nameField.stringValue, restoreFocus: false)
        }

        func commitRename() {
            finishRename(with: nameField.currentEditor()?.string ?? nameField.stringValue, restoreFocus: false)
        }

        func cancelRename() -> Bool {
            guard editor.superview != nil else { return false }
            finishRename(with: nil, restoreFocus: true)
            return true
        }

        private func finishRename(with enteredName: String?, restoreFocus: Bool) {
            guard editor.superview != nil else { return }
            nameField.delegate = nil
            alphaValue = 1
            renameButton.setAccessibilityElement(true)
            editor.removeFromSuperview()
            if let enteredName {
                let normalized = enteredName.components(separatedBy: .newlines).joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                name = normalized.isEmpty ? nil : normalized
                updateName()
                onNameChange?(name)
            }
            if restoreFocus { window?.makeFirstResponder(renameButton) }
            nameField.delegate = self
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
        var secondaryAction: Selector?

        override func rightMouseDown(with event: NSEvent) {
            guard let secondaryAction else { return super.rightMouseDown(with: event) }
            if isEnabled { sendAction(secondaryAction, to: target) }
        }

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

    }

    private final class DragRail: NSView {
        var onWindowDrag: ((NSEvent) -> Void)?

        override var mouseDownCanMoveWindow: Bool { false }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            onWindowDrag?(event)
        }

        override func mouseDragged(with event: NSEvent) {
            onWindowDrag?(event)
        }

        override func mouseUp(with event: NSEvent) {
            onWindowDrag?(event)
        }
    }
}
