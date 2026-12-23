import AppKit

@MainActor
enum SettingsForm {
    nonisolated static let width: CGFloat = 680
    nonisolated static let inset: CGFloat = 24
    nonisolated static let groupWidth = width - 2 * inset
    nonisolated static let rowWidth = groupWidth - 28
    nonisolated static let menuWidth: CGFloat = 208

    static func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        return field
    }

    static func note(_ text: String = "", width: CGFloat = rowWidth) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: 12)
        field.textColor = .secondaryLabelColor
        field.preferredMaxLayoutWidth = width
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        return field
    }

    static func vertical(_ views: [NSView], spacing: CGFloat = 4) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    static func horizontal(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        return stack
    }

    static func divider() -> NSView {
        let line = SettingsDivider()
        NSLayoutConstraint.activate([
            line.widthAnchor.constraint(equalToConstant: rowWidth),
            line.heightAnchor.constraint(equalToConstant: 1)
        ])
        return line
    }

    static func row(
        _ leading: NSView, _ trailing: NSView? = nil,
        width: CGFloat = rowWidth, height: CGFloat = 34
    ) -> NSStackView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let views = [leading, spacer] + (trailing.map { [$0] } ?? [])
        let row = horizontal(views, spacing: trailing == nil ? 0 : 6)
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: height).isActive = true
        return row
    }

    static func group(_ rows: [NSView], title: String? = nil) -> SettingsSurface {
        var views: [NSView] = []
        for (index, row) in rows.enumerated() {
            if index != 0 { views.append(divider()) }
            views.append(row)
        }
        let stack = vertical(views, spacing: 0)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        let group = SettingsSurface(stack)
        group.widthAnchor.constraint(equalToConstant: groupWidth).isActive = true
        if let title { group.setAccessibilityLabel(title) }
        return group
    }

    static func section(_ title: String, _ rows: [NSView], subtitle: String? = nil) -> NSStackView {
        let header = label(title, size: 14, weight: .semibold)
        let surface = group(rows, title: title)
        if let subtitle {
            let headerStack = vertical([header, note(subtitle, width: groupWidth)], spacing: 3)
            return vertical([headerStack, surface], spacing: 8)
        }
        return vertical([header, surface], spacing: 5)
    }

    static func labeled(_ title: String, control: NSControl) -> NSStackView {
        control.setAccessibilityLabel(title)
        return row(label(title, weight: .medium), control)
    }

    static func popup(_ control: NSPopUpButton) {
        control.widthAnchor.constraint(equalToConstant: menuWidth).isActive = true
        control.cell?.lineBreakMode = .byTruncatingTail
    }

    static func pane(_ views: [NSView]) -> NSStackView {
        let stack = vertical(views, spacing: 15)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: inset, bottom: 24, right: inset)
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        return stack
    }
}

@MainActor
private final class SettingsDivider: NSView {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.separatorColor.setFill()
            NSBezierPath(rect: bounds).fill()
        }
    }
}

@MainActor
final class SettingsSurface: NSView {
    enum Style {
        case group
        case accent
        case error
    }

    var style: Style {
        didSet { needsDisplay = true }
    }

    init(_ view: NSView, style: Style = .group, cornerRadius: CGFloat = 10) {
        self.style = style
        self.cornerRadius = cornerRadius
        super.init(frame: .zero)
        addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { return nil }

    private let cornerRadius: CGFloat

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
                                xRadius: cornerRadius, yRadius: cornerRadius)
        switch style {
        case .group:
            NSColor.controlBackgroundColor.setFill()
            path.fill()
            NSColor.separatorColor.setStroke()
            path.stroke()
        case .accent, .error:
            let tint: NSColor = style == .accent ? .controlAccentColor : .systemRed
            tint.withAlphaComponent(0.13).setFill()
            path.fill()
        }
    }
}

@MainActor
final class SettingsShortcutNotice: NSView {
    private static let errorText = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 1.0, green: 0.68, blue: 0.66, alpha: 1)
        }
        return NSColor(srgbRed: 0.63, green: 0.15, blue: 0.19, alpha: 1)
    }

    private let icon = NSImageView()
    private let primary = SettingsForm.note(width: SettingsForm.rowWidth - 45)
    private let detail = SettingsForm.note(width: SettingsForm.rowWidth - 45)
    private let surface: SettingsSurface

    init() {
        primary.font = .systemFont(ofSize: 12, weight: .semibold)
        let text = SettingsForm.vertical([primary, detail], spacing: 3)
        let content = SettingsForm.horizontal([icon, text])
        content.alignment = .top
        content.edgeInsets = .init(top: 8, left: 10, bottom: 8, right: 10)
        surface = SettingsSurface(content, style: .accent, cornerRadius: 7)
        super.init(frame: .zero)
        icon.setAccessibilityElement(false)
        addSubview(surface)
        surface.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        isHidden = true
    }

    required init?(coder: NSCoder) { return nil }

    func display(_ message: String, detail extra: String?, isError: Bool) {
        let symbol = isError ? "exclamationmark.triangle" : "keyboard"
        let tint: NSColor = isError ? .systemRed : .controlAccentColor
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.contentTintColor = tint
        primary.textColor = isError ? Self.errorText : .labelColor
        primary.stringValue = message
        detail.stringValue = extra ?? ""
        detail.isHidden = extra == nil
        surface.style = isError ? .error : .accent
        isHidden = false
    }
}
