import AppKit
import QuartzCore

@MainActor
final class PanelVisibilityAnimation {
    private static let transformKey = "panelVisibilityTransform"
    private static let snapshotTimeout: Duration = .milliseconds(200)

    private struct Transition {
        let id = UUID()
        let revealing: Bool
        let style: PanelAnimationStyle
        let direction: PanelAnimationDirection
        let duration: TimeInterval
        let completion: (@MainActor @Sendable () -> Void)?
    }

    @MainActor
    private struct Overlay {
        let panel: NSPanel
        let surface: CALayer

        init(snapshot: NSImage, source: NSWindow) {
            let frame = source.frame
            // Leave room for the largest tilt, perspective enlargement, movement and the shadow.
            let padding = ceil(max(frame.width, frame.height) * 0.14 + 72)
            let paddedFrame = frame.insetBy(dx: -padding, dy: -padding)
            panel = NSPanel(contentRect: paddedFrame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            panel.ignoresMouseEvents = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.level = source.level
            panel.collectionBehavior = source.collectionBehavior
            // Keep the full buffer even when it extends beyond the source display.
            panel.setFrame(paddedFrame, display: false)

            let canvas = NSView(frame: CGRect(origin: .zero, size: paddedFrame.size))
            canvas.wantsLayer = true
            panel.contentView = canvas
            surface = CALayer()
            surface.bounds = CGRect(origin: .zero, size: frame.size)
            surface.position = CGPoint(x: paddedFrame.width / 2, y: paddedFrame.height / 2)
            surface.contents = snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil)
            surface.contentsScale = source.backingScaleFactor
            let cornerRadius = source.contentView?.layer?.cornerRadius ?? 0
            surface.shadowPath = CGPath(roundedRect: surface.bounds, cornerWidth: cornerRadius,
                                        cornerHeight: cornerRadius, transform: nil)
            surface.shadowColor = NSColor.black.cgColor
            surface.shadowOpacity = source.hasShadow ? 0.30 : 0
            surface.shadowOffset = CGSize(width: 0, height: -6)
            surface.shadowRadius = 16
            canvas.layer?.addSublayer(surface)
        }
    }

    private var transition: Transition?
    private var snapshotDeadline: Task<Void, Never>?
    private var overlay: Overlay?

    var isConcealing: Bool { transition?.revealing == false }

    func reveal(_ window: NSWindow, settings: PanelAnimationSettings) {
        reveal(
            window, style: settings.style, direction: settings.direction,
            durationMilliseconds: settings.timing.revealMilliseconds,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }

    func conceal(
        _ window: NSWindow, settings: PanelAnimationSettings,
        completion: @escaping @MainActor @Sendable () -> Void
    ) {
        conceal(
            window, style: settings.style, direction: settings.direction,
            durationMilliseconds: settings.timing.concealMilliseconds,
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            completion: completion
        )
    }

    func cancel(in window: NSWindow) {
        transition = nil
        cancelSnapshotDeadline()
        overlay?.panel.close()
        overlay = nil
        setAlpha(1, of: window)
    }

    func reveal(
        _ window: NSWindow, style: PanelAnimationStyle, direction: PanelAnimationDirection,
        durationMilliseconds: Int, reduceMotion: Bool
    ) {
        guard !window.isVisible || isConcealing else { return }
        if !window.isVisible { setAlpha(reduceMotion ? 1 : 0, of: window) }
        start(
            Transition(revealing: true, style: style, direction: direction,
                       duration: reduceMotion ? 0 : Double(durationMilliseconds) / 1000, completion: nil),
            in: window
        )
    }

    func conceal(
        _ window: NSWindow, style: PanelAnimationStyle, direction: PanelAnimationDirection,
        durationMilliseconds: Int, reduceMotion: Bool,
        completion: @escaping @MainActor @Sendable () -> Void
    ) {
        guard !isConcealing else { return }
        start(
            Transition(revealing: false, style: style, direction: direction,
                       duration: reduceMotion ? 0 : Double(durationMilliseconds) / 1000, completion: completion),
            in: window
        )
    }

    private func start(_ next: Transition, in window: NSWindow) {
        let interruptsTransition = transition != nil
        transition = next
        cancelSnapshotDeadline()

        if next.duration <= 0 {
            finish(next, in: window)
        } else if PanelWindowSnapshot.usesLiveContent(in: window) {
            // A live window keeps the animated loader above WebKit from its first visible frame.
            if let overlay {
                setAlpha(overlay.panel.alphaValue, of: window)
                overlay.panel.close()
                self.overlay = nil
            }
            fadeWindow(for: next, in: window)
        } else if let overlay {
            let startPose = overlay.surface.presentation()?.transform ?? overlay.surface.transform
            animateOverlay(overlay, from: startPose, for: next, in: window)
        } else if interruptsTransition || (next.style == .fade && next.direction == .stationary) {
            fadeWindow(for: next, in: window)
        } else {
            captureWindow(for: next, in: window)
        }
    }

    private func captureWindow(for next: Transition, in window: NSWindow) {
        // App.swift orders the real window on screen immediately after reveal returns.
        Task { [weak self, weak window] in
            guard let self, let window, transition?.id == next.id else { return }
            let frame = window.frame
            snapshotDeadline = Task { [weak self, weak window] in
                do { try await Task.sleep(for: Self.snapshotTimeout) } catch { return }
                guard let self, let window, transition?.id == next.id else { return }
                cancelSnapshotDeadline()
                fadeWindow(for: next, in: window)
            }
            PanelWindowSnapshot.capture(window) { [weak self, weak window] image in
                guard let self, let window, transition?.id == next.id, snapshotDeadline != nil else { return }
                cancelSnapshotDeadline()
                guard let image, window.isVisible, window.frame == frame else {
                    fadeWindow(for: next, in: window)
                    return
                }
                let temporary = Overlay(snapshot: image, source: window)
                overlay = temporary
                let startPose = next.revealing ? restingTransform(for: next, size: temporary.surface.bounds.size) :
                    CATransform3DIdentity
                temporary.surface.transform = startPose
                temporary.panel.alphaValue = window.alphaValue
                temporary.panel.order(.above, relativeTo: window.windowNumber)
                setAlpha(0, of: window)
                animateOverlay(temporary, from: startPose, for: next, in: window)
            }
        }
    }

    private func cancelSnapshotDeadline() {
        snapshotDeadline?.cancel()
        snapshotDeadline = nil
    }

    private func fadeWindow(for next: Transition, in window: NSWindow) {
        animateAlpha(of: window, to: next.revealing ? 1 : 0, duration: next.duration) { [weak self, weak window] in
            guard let window else { return }
            self?.finish(next, in: window)
        }
    }

    private func animateOverlay(_ overlay: Overlay, from start: CATransform3D, for next: Transition, in window: NSWindow) {
        let end = next.revealing ? CATransform3DIdentity : restingTransform(for: next, size: overlay.surface.bounds.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overlay.surface.removeAnimation(forKey: Self.transformKey)
        overlay.surface.transform = end
        if !CATransform3DEqualToTransform(start, end) {
            overlay.surface.add(transformAnimation(from: start, to: end, for: next), forKey: Self.transformKey)
        }
        CATransaction.commit()
        animateAlpha(of: overlay.panel, to: next.revealing ? 1 : 0, duration: next.duration) { [weak self, weak window] in
            guard let window else { return }
            self?.finish(next, in: window)
        }
    }

    private func finish(_ finished: Transition, in window: NSWindow) {
        guard transition?.id == finished.id else { return }
        transition = nil
        cancelSnapshotDeadline()
        setAlpha(finished.revealing ? 1 : 0, of: window)
        overlay?.panel.close()
        overlay = nil
        finished.completion?()
    }

    private func setAlpha(_ alpha: CGFloat, of window: NSWindow) {
        animateAlpha(of: window, to: alpha, duration: 0)
    }

    private func animateAlpha(
        of window: NSWindow, to alpha: CGFloat, duration: TimeInterval,
        completion: (@MainActor @Sendable () -> Void)? = nil
    ) {
        let callback: (@Sendable () -> Void)? = completion.map { completion in
            { @Sendable in MainActor.assumeIsolated { completion() } }
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: alpha == 0 ? .easeIn : .easeOut)
            window.animator().alphaValue = alpha
        }, completionHandler: callback)
    }

    private func restingTransform(for transition: Transition, size: CGSize) -> CATransform3D {
        switch transition.style {
        case .fade:
            return translation(from: transition.direction, distance: 7)
        case .slide:
            let direction = transition.direction == .stationary ? .fromBottom : transition.direction
            return translation(from: direction, distance: 18)
        case .scale:
            return CATransform3DMakeScale(0.96, 0.96, 1)
        case .spring:
            return CATransform3DMakeScale(0.90, 0.90, 1)
        case .zoomOut:
            return CATransform3DMakeScale(1.09, 1.09, 1)
        case .pop:
            return CATransform3DMakeScale(0.83, 0.83, 1)
        case .bounce:
            return CATransform3DMakeTranslation(0, -26, 0)
        case .tilt:
            return CATransform3DMakeRotation(-.pi / 24, 0, 0, 1)
        case .flipHorizontal, .flipVertical:
            var perspective = CATransform3DIdentity
            perspective.m34 = -1 / max(1_000, 3 * max(size.width, size.height))
            return transition.style == .flipHorizontal ?
                CATransform3DRotate(perspective, .pi / 3, 0, 1, 0) :
                CATransform3DRotate(perspective, .pi / 3, 1, 0, 0)
        }
    }

    private func translation(from direction: PanelAnimationDirection, distance: CGFloat) -> CATransform3D {
        switch direction {
        case .stationary: return CATransform3DIdentity
        case .fromBottom: return CATransform3DMakeTranslation(0, -distance, 0)
        case .fromTop: return CATransform3DMakeTranslation(0, distance, 0)
        case .fromLeft: return CATransform3DMakeTranslation(-distance, 0, 0)
        case .fromRight: return CATransform3DMakeTranslation(distance, 0, 0)
        }
    }

    private func transformAnimation(from start: CATransform3D, to end: CATransform3D, for next: Transition) -> CAPropertyAnimation {
        if next.revealing, next.style == .pop || next.style == .bounce {
            let animation = CAKeyframeAnimation(keyPath: "transform")
            let accent = next.style == .pop ? CATransform3DMakeScale(1.045, 1.045, 1) : CATransform3DMakeTranslation(0, 7, 0)
            let settle = next.style == .pop ? CATransform3DMakeScale(0.99, 0.99, 1) : CATransform3DMakeTranslation(0, -3, 0)
            animation.values = [start, accent, settle, end].map { NSValue(caTransform3D: $0) }
            animation.keyTimes = [0, 0.57, 0.80, 1]
            animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
            animation.duration = next.duration
            return animation
        }

        let animation: CABasicAnimation
        if next.style == .spring {
            let effect = CASpringAnimation(keyPath: "transform")
            effect.stiffness = 420
            effect.damping = 27
            effect.duration = effect.settlingDuration
            effect.speed = Float(effect.duration / next.duration)
            animation = effect
        } else {
            animation = CABasicAnimation(keyPath: "transform")
            animation.duration = next.duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        }
        animation.fromValue = NSValue(caTransform3D: start)
        animation.toValue = NSValue(caTransform3D: end)
        return animation
    }
}
