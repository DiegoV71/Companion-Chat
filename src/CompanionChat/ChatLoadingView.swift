import AppKit
import Lottie
import WebKit

@MainActor
final class ChatPageContainer: NSView {
    enum LoadingState {
        case loading
        case placeholder
        case presented
        case imagePreviewTransition
    }

    let loadingOverlay = NSView()
    private let loadingContent = NSStackView()
    private let animationView: LottieAnimationView?
    private weak var webContent: WKWebView?
    private var webSizeConstraints: [NSLayoutConstraint] = []
    private var fallbackIndicator: NSProgressIndicator?
    private var state: LoadingState = .loading
    private var surfaceColor: NSColor?
    private var animationTint: NSColor?
    private var isAnimating = false
    var isShowingLoadingOverlay: Bool { state != .presented }

    static func defaultSurface(in appearance: NSAppearance) -> NSColor {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .black : .white
    }

    init() {
        animationView = LottieAnimation.named("companion-chat-loader", bundle: .main)
            .map { LottieAnimationView(animation: $0) }
        super.init(frame: .zero)

        loadingOverlay.wantsLayer = true
        loadingOverlay.translatesAutoresizingMaskIntoConstraints = false

        loadingContent.orientation = .vertical
        loadingContent.alignment = .centerX
        loadingContent.spacing = 12
        loadingContent.translatesAutoresizingMaskIntoConstraints = false
        loadingContent.setAccessibilityElement(true)
        loadingContent.setAccessibilityRole(.progressIndicator)
        loadingOverlay.addSubview(loadingContent)

        if let animationView {
            animationView.loopMode = .loop
            animationView.currentProgress = 0
            animationView.setAccessibilityElement(false)
            addLoadingElement(animationView, size: 132)
        } else {
            configureFallback()
        }

        NSLayoutConstraint.activate([
            loadingContent.centerXAnchor.constraint(equalTo: loadingOverlay.centerXAnchor),
            loadingContent.centerYAnchor.constraint(equalTo: loadingOverlay.centerYAnchor)
        ])
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displayOptionsChanged(_:)),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        updateSurfaceColor()
        updatePlayback()
    }

    required init?(coder: NSCoder) { nil }

    private func configureFallback() {
        if let mark = NSImage(named: "CompanionChatMenu")?.copy() as? NSImage ??
            NSImage(systemSymbolName: "bubble.left", accessibilityDescription: nil) {
            mark.isTemplate = true
            let logo = NSImageView(image: mark)
            logo.imageScaling = .scaleProportionallyUpOrDown
            logo.contentTintColor = .secondaryLabelColor
            logo.setAccessibilityElement(false)
            addLoadingElement(logo, size: 24)
        }

        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.controlSize = .small
        indicator.isIndeterminate = true
        indicator.isDisplayedWhenStopped = false
        indicator.setAccessibilityElement(false)
        addLoadingElement(indicator, size: 16)
        fallbackIndicator = indicator
    }

    private func addLoadingElement(_ view: NSView, size: CGFloat) {
        loadingContent.addArrangedSubview(view)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: size),
            view.heightAnchor.constraint(equalToConstant: size)
        ])
    }

    func addWebContent(_ view: WKWebView) {
        webContent = view
        view.alphaValue = hidesWebContent ? 0 : 1
        updateSurfaceColor()
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor)
        ])
        setWebSize(nil)
    }

    private func setWebSize(_ size: NSSize?) {
        guard let view = webContent else { return }
        NSLayoutConstraint.deactivate(webSizeConstraints)
        if let size {
            webSizeConstraints = [
                view.widthAnchor.constraint(equalToConstant: size.width),
                view.heightAnchor.constraint(equalToConstant: size.height)
            ]
        } else {
            webSizeConstraints = [
                view.widthAnchor.constraint(equalTo: widthAnchor),
                view.heightAnchor.constraint(equalTo: heightAnchor)
            ]
        }
        NSLayoutConstraint.activate(webSizeConstraints)
    }

    func setSurfaceColor(_ color: NSColor) {
        surfaceColor = color
        updateSurfaceColor()
    }

    func setLoadingState(_ state: LoadingState) {
        if self.state == .imagePreviewTransition && state != .imagePreviewTransition { setWebSize(nil) }
        self.state = state
        if state != .imagePreviewTransition { loadingOverlay.alphaValue = 1 }
        webContent?.alphaValue = hidesWebContent ? 0 : 1
        loadingOverlay.isHidden = !isShowingLoadingOverlay
        loadingContent.isHidden = state != .loading && state != .imagePreviewTransition
        updatePlayback()
    }

    private var hidesWebContent: Bool { state == .loading || state == .placeholder }

    func beginImagePreviewTransition(to size: NSSize) {
        if state != .imagePreviewTransition { loadingOverlay.alphaValue = 0 }
        setLoadingState(.imagePreviewTransition)
        // Lay out ChatGPT once at its destination while the native window moves.
        setWebSize(size)
        layoutSubtreeIfNeeded()
    }

    func endImagePreviewTransition() {
        guard state == .imagePreviewTransition else { return }
        setLoadingState(.presented)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateSurfaceColor()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowVisibilityChanged(_:)),
                name: NSWindow.didChangeOcclusionStateNotification, object: window
            )
        }
        updatePlayback()
    }

    override func viewDidHide() {
        super.viewDidHide()
        updatePlayback()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updatePlayback()
    }

    @objc private func windowVisibilityChanged(_ notification: Notification) {
        updatePlayback()
    }

    @objc private func displayOptionsChanged(_ notification: Notification) {
        updatePlayback()
    }

    private func updateSurfaceColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let background = (surfaceColor ?? Self.defaultSurface(in: effectiveAppearance)).withAlphaComponent(1).cgColor
            loadingOverlay.layer?.backgroundColor = background
            if let color = NSColor(cgColor: background), webContent?.underPageBackgroundColor != color {
                webContent?.underPageBackgroundColor = color
            }
            if let animationView, let tint = NSColor.secondaryLabelColor.usingColorSpace(.deviceRGB), tint != animationTint {
                animationTint = tint
                let value = ColorValueProvider(LottieColor(
                    r: tint.redComponent, g: tint.greenComponent, b: tint.blueComponent, a: tint.alphaComponent
                ))
                animationView.setValueProvider(value, keypath: AnimationKeypath(keypath: "**.Ink.Color"))
            }
        }
    }

    private func updatePlayback() {
        loadingContent.setAccessibilityLabel(L10n.text("Загрузка ChatGPT…"))
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        fallbackIndicator?.isHidden = reduceMotion
        let shouldAnimate = !reduceMotion && (state == .loading || state == .imagePreviewTransition) && !isHiddenOrHasHiddenAncestor &&
            window?.isVisible == true && window?.occlusionState.contains(.visible) == true
        guard shouldAnimate != isAnimating else { return }
        isAnimating = shouldAnimate
        if shouldAnimate {
            animationView?.play()
            fallbackIndicator?.startAnimation(nil)
        } else {
            animationView?.stop()
            fallbackIndicator?.stopAnimation(nil)
        }
    }
}
