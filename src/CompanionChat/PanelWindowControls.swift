import AppKit

@MainActor
final class PanelWindowControls: NSStackView {
    private let closeButton: TrafficLightButton
    private let minimizeButton: TrafficLightButton
    private let expandButton: TrafficLightButton
    private let closeLabel: String
    private var hoverArea: NSTrackingArea?
    private var expanded = false
    private var expandShortcut: String?

    init(
        closeTarget: AnyObject?, closeAction: Selector?, minimizeAction: Selector?,
        expandTarget: AnyObject?, expandAction: Selector?, closeLabel: String
    ) {
        closeButton = TrafficLightButton(.close, target: closeTarget, action: closeAction)
        minimizeButton = TrafficLightButton(.minimize, target: closeTarget, action: minimizeAction)
        expandButton = TrafficLightButton(.expand, target: expandTarget, action: expandAction)
        self.closeLabel = closeLabel
        super.init(frame: .zero)

        orientation = .horizontal
        alignment = .centerY
        spacing = 0
        for button in [closeButton, minimizeButton, expandButton] {
            addArrangedSubview(button)
        }
        minimizeButton.setHint(L10n.text("Свернуть окно"))
        setShortcutHints(close: nil, expand: nil)
    }

    required init?(coder: NSCoder) { nil }

    func setExpanded(_ expanded: Bool) {
        self.expanded = expanded
        expandButton.kind = expanded ? .restore : .expand
        expandButton.setHint(
            expanded ? L10n.text("Восстановить размер окна") : L10n.text("Развернуть окно"),
            shortcut: expandShortcut
        )
    }

    func setShortcutHints(close: String?, expand: String?) {
        closeButton.setHint(closeLabel, shortcut: close)
        expandShortcut = expand
        setExpanded(expanded)
    }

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

    override func mouseEntered(with event: NSEvent) { setShowsSymbols(true) }
    override func mouseExited(with event: NSEvent) { setShowsSymbols(false) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setShowsSymbols(false)
    }

    private func setShowsSymbols(_ shows: Bool) {
        for button in [closeButton, minimizeButton, expandButton] {
            button.showsSymbol = shows
        }
    }

    private final class TrafficLightButton: NSButton {
        enum Kind {
            case close, minimize, expand, restore

            var color: NSColor {
                switch self {
                case .close: NSColor(srgbRed: 1.00, green: 0.37, blue: 0.34, alpha: 1)
                case .minimize: NSColor(srgbRed: 1.00, green: 0.74, blue: 0.18, alpha: 1)
                case .expand, .restore: NSColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1)
                }
            }
        }

        var kind: Kind { didSet { needsDisplay = true } }
        var showsSymbol = false { didSet { needsDisplay = true } }

        private var circle: NSBezierPath {
            NSBezierPath(ovalIn: bounds.insetBy(dx: (bounds.width - 12) / 2, dy: (bounds.height - 12) / 2))
        }

        init(_ kind: Kind, target: AnyObject?, action: Selector?) {
            self.kind = kind
            super.init(frame: .zero)
            self.target = target
            self.action = action
            setButtonType(.momentaryPushIn)
            isBordered = false
            isEnabled = action != nil
            widthAnchor.constraint(equalToConstant: 20).isActive = true
            heightAnchor.constraint(equalToConstant: 20).isActive = true
        }

        required init?(coder: NSCoder) { nil }

        func setHint(_ label: String, shortcut: String? = nil) {
            let shortcut = shortcut?.isEmpty == false ? shortcut : nil
            setAccessibilityLabel(label)
            setAccessibilityHelp(shortcut.map { L10n.text("Сочетание клавиш %@", $0) })
            toolTip = shortcut.map { "\(label)  \($0)" } ?? label
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func highlight(_ flag: Bool) {
            super.highlight(flag)
            needsDisplay = true
        }

        override var focusRingMaskBounds: NSRect { circle.bounds }

        override func drawFocusRingMask() {
            circle.fill()
        }

        override func draw(_ dirtyRect: NSRect) {
            let shape = circle
            let color = isHighlighted ? kind.color.blended(withFraction: 0.18, of: .black) ?? kind.color : kind.color
            color.withAlphaComponent(isEnabled ? 1 : 0.4).setFill()
            shape.fill()
            NSColor.black.withAlphaComponent(0.12).setStroke()
            shape.lineWidth = 0.5
            shape.stroke()
            if showsSymbol || isHighlighted { drawSymbol() }
        }

        private func drawSymbol() {
            let path = NSBezierPath()
            func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: NSPoint(x: bounds.midX + x, y: bounds.midY + y)) }
            func line(_ x: CGFloat, _ y: CGFloat) { path.line(to: NSPoint(x: bounds.midX + x, y: bounds.midY + y)) }

            let ink = NSColor.black.withAlphaComponent(0.58)
            switch kind {
            case .close:
                move(-2, -2)
                line(2, 2)
                move(-2, 2)
                line(2, -2)
            case .minimize:
                move(-2.5, 0)
                line(2.5, 0)
            case .expand:
                move(-3, 0)
                line(-3, 3)
                line(0, 3)
                path.close()
                move(3, 0)
                line(3, -3)
                line(0, -3)
                path.close()
                ink.setFill()
                path.fill()
                return
            case .restore:
                move(-0.75, 2.75)
                line(-0.75, 0.75)
                line(-2.75, 0.75)
                move(0.75, -2.75)
                line(0.75, -0.75)
                line(2.75, -0.75)
            }
            ink.setStroke()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.lineWidth = 1
            path.stroke()
        }
    }
}
