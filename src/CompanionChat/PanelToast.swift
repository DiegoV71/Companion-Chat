import AppKit

@MainActor
final class PanelToast: NSView {
    enum Severity {
        case info
        case success
        case warning

        var symbol: String {
            switch self {
            case .info: return "info.circle.fill"
            case .success: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            }
        }

        var tint: NSColor {
            switch self {
            case .info: return .secondaryLabelColor
            case .success: return PanelToast.successTint
            case .warning: return .systemOrange
            }
        }
    }

    private static let successTint = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 113.0 / 255, green: 235.0 / 255, blue: 206.0 / 255, alpha: 1)
        }
        return NSColor(srgbRed: 8.0 / 255, green: 122.0 / 255, blue: 101.0 / 255, alpha: 1)
    }

    private static let cornerRadius: CGFloat = 12
    private static let padding: CGFloat = 11
    private static let iconSize: CGFloat = 18
    private static let gap: CGFloat = 8
    private static let dismissSize: CGFloat = 20
    private static let titleInset = padding + iconSize + gap

    private let titleLabel: NSTextField
    private let actions: [NSButton]
    private let dismiss: NSButton?
    private let actionStack = NSStackView()
    private let surface = NSVisualEffectView()

    init(title: String, severity: Severity = .info, actions: [NSButton] = [], dismiss: NSButton? = nil) {
        titleLabel = NSTextField(wrappingLabelWithString: title)
        self.actions = actions
        self.dismiss = dismiss
        super.init(frame: .zero)

        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.26
        layer?.shadowRadius = 8
        layer?.shadowOffset = CGSize(width: 0, height: -3)

        surface.translatesAutoresizingMaskIntoConstraints = false
        surface.material = .popover
        surface.blendingMode = .withinWindow
        surface.state = .active
        surface.setAccessibilityElement(false)
        surface.wantsLayer = true
        surface.layer?.cornerRadius = Self.cornerRadius
        surface.layer?.masksToBounds = true
        surface.layer?.borderWidth = 1
        addSubview(surface)

        let icon = NSImageView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.image = NSImage(systemSymbolName: severity.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))
        icon.contentTintColor = severity.tint
        icon.setAccessibilityElement(false)
        addSubview(icon)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.isSelectable = false
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(titleLabel)

        let titleTrailing: NSLayoutConstraint
        if let dismiss {
            dismiss.translatesAutoresizingMaskIntoConstraints = false
            dismiss.setAccessibilityLabel(dismiss.title)
            dismiss.toolTip = dismiss.title
            dismiss.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            dismiss.imagePosition = .imageOnly
            dismiss.isBordered = false
            dismiss.contentTintColor = .secondaryLabelColor
            addSubview(dismiss)
            NSLayoutConstraint.activate([
                dismiss.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding - 2),
                dismiss.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding + 2),
                dismiss.widthAnchor.constraint(equalToConstant: Self.dismissSize),
                dismiss.heightAnchor.constraint(equalTo: dismiss.widthAnchor)
            ])
            titleTrailing = titleLabel.trailingAnchor.constraint(equalTo: dismiss.leadingAnchor, constant: -Self.gap)
        } else {
            titleTrailing = titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding)
        }

        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
            icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.titleInset),
            titleTrailing,
            bottomAnchor.constraint(greaterThanOrEqualTo: icon.bottomAnchor, constant: Self.padding)
        ])

        if actions.isEmpty {
            let bottom = bottomAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: Self.padding)
            bottom.priority = .defaultHigh
            bottom.isActive = true
        } else {
            actionStack.translatesAutoresizingMaskIntoConstraints = false
            actionStack.orientation = .horizontal
            actionStack.alignment = .centerY
            actionStack.spacing = 6
            for button in actions {
                button.bezelStyle = .rounded
                button.controlSize = .small
                actionStack.addArrangedSubview(button)
            }
            addSubview(actionStack)
            NSLayoutConstraint.activate([
                actionStack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: Self.gap),
                actionStack.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
                actionStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.padding),
                actionStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.padding)
            ])
        }
        updateBorder()
    }

    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let bodyWidth = newSize.width - Self.titleInset - Self.padding
        guard bodyWidth > 0 else { return }

        let titleWidth = bodyWidth - (dismiss == nil ? 0 : Self.dismissSize + Self.gap - 2)
        if titleWidth > 0, titleLabel.preferredMaxLayoutWidth != titleWidth {
            titleLabel.preferredMaxLayoutWidth = titleWidth
        }

        let visibleActions = actions.filter { !$0.isHidden }
        let actionWidth = visibleActions.reduce(0) { $0 + $1.fittingSize.width }
            + CGFloat(max(0, visibleActions.count - 1)) * actionStack.spacing
        let orientation: NSUserInterfaceLayoutOrientation = actionWidth > bodyWidth ? .vertical : .horizontal
        if actionStack.orientation != orientation {
            actionStack.orientation = orientation
            actionStack.alignment = orientation == .vertical ? .leading : .centerY
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, window.isVisible else { return }
        NSAccessibility.post(
            element: window, notification: .announcementRequested,
            userInfo: [
                .announcement: titleLabel.stringValue,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue
            ]
        )
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorder()
    }

    private func updateBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            surface.layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}
