import AppKit

@MainActor
final class PanelSnapPreview {
    private weak var owner: NSWindow?
    private var panel: NSPanel?
    private var previewedFrame: NSRect?

    init(owner: NSWindow) {
        self.owner = owner
    }

    func show(_ frame: NSRect?) {
        guard frame != previewedFrame else { return }
        previewedFrame = frame
        guard let frame, let owner else {
            panel?.orderOut(nil)
            return
        }
        let preview = panel ?? makePanel(for: owner)
        panel = preview
        if !preview.isVisible {
            owner.effectiveAppearance.performAsCurrentDrawingAppearance {
                preview.contentView?.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.13).cgColor
                preview.contentView?.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.32).cgColor
            }
        }
        if preview.frame.size == frame.size {
            preview.setFrameOrigin(frame.origin)
        } else {
            preview.setFrame(frame, display: false, animate: false)
        }
        if !preview.isVisible {
            preview.order(.below, relativeTo: owner.windowNumber)
        }
    }

    private func makePanel(for owner: NSWindow) -> NSPanel {
        let preview = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: true)
        preview.isOpaque = false
        preview.animationBehavior = .none
        preview.backgroundColor = .clear
        preview.hasShadow = false
        preview.ignoresMouseEvents = true
        preview.isExcludedFromWindowsMenu = true
        preview.level = owner.level
        preview.collectionBehavior = owner.collectionBehavior
        let outline = NSView()
        outline.wantsLayer = true
        outline.layer?.cornerRadius = 14
        outline.layer?.borderWidth = 1
        preview.contentView = outline
        return preview
    }
}
