import AppKit

@MainActor
final class CompanionPanel: NSPanel {
    var runKeyEquivalent: ((NSEvent) -> Bool)?
    var cancelAction: (() -> Bool)?
    var onDragModifiersChanged: ((NSEvent) -> Void)?
    var frameBeforeImagePreview: NSRect?
    var isShowingImagePreview: Bool { frameBeforeImagePreview != nil }
    var chatFrame: NSRect { frameBeforeImagePreview ?? frame }

    convenience init() {
        self.init(
            contentRect: NSRect(origin: .zero, size: WindowPlacement.defaultSize),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
    }

    func configureShell(delegate: NSWindowDelegate) {
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isOpaque = false
        backgroundColor = .clear
        titlebarSeparatorStyle = .none
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        self.delegate = delegate
        animationBehavior = .none
        // The drag rail moves the panel and owns the snap gesture.
        // Disable AppKit's separate title-bar drag for this window.
        isMovable = false
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        minSize = WindowPlacement.minimumSize
        tabbingMode = .disallowed
    }

    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval {
        0.18
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        runKeyEquivalent?(event) == true || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .flagsChanged { onDragModifiersChanged?(event) }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        if cancelAction?() != true {
            super.cancelOperation(sender)
        }
    }
}
