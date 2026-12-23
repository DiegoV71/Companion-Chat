import AppKit
import WebKit

@MainActor
enum PanelWindowSnapshot {
    static func usesLiveContent(in window: NSWindow) -> Bool {
        window.contentView.map(containsLoadingPage) ?? false
    }

    static func capture(_ window: NSWindow, completion: @escaping @MainActor (NSImage?) -> Void) {
        guard let content = window.contentView, !containsLoadingPage(content) else {
            completion(nil)
            return
        }
        content.layoutSubtreeIfNeeded()
        let bounds = content.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            completion(nil)
            return
        }
        guard let webView = visibleWebView(in: content) else {
            completion(render(content, webImage: nil, webFrame: .zero))
            return
        }

        let webBounds = webView.bounds
        let webFrame = webView.convert(webBounds, to: content)
        let configuration = WKSnapshotConfiguration()
        configuration.rect = webBounds
        configuration.afterScreenUpdates = false
        webView.takeSnapshot(with: configuration) { [weak window, weak content, weak webView] image, _ in
            guard let window, let content, let webView, let image,
                  window.contentView === content, content.bounds == bounds,
                  !containsLoadingPage(content), visibleWebView(in: content) === webView,
                  webView.bounds == webBounds,
                  webView.convert(webBounds, to: content) == webFrame else {
                completion(nil)
                return
            }
            completion(render(content, webImage: image, webFrame: webFrame))
        }
    }

    private static func containsLoadingPage(_ view: NSView) -> Bool {
        guard !view.isHidden, view.alphaValue > 0 else { return false }
        if let page = view as? ChatPageContainer { return page.isShowingLoadingOverlay }
        return view.subviews.contains(where: containsLoadingPage)
    }

    private static func visibleWebView(in view: NSView) -> WKWebView? {
        guard !view.isHidden, view.alphaValue > 0 else { return nil }
        if let webView = view as? WKWebView, !webView.bounds.isEmpty { return webView }
        for subview in view.subviews {
            if let webView = visibleWebView(in: subview) { return webView }
        }
        return nil
    }

    private static func render(_ content: NSView, webImage: NSImage?, webFrame: NSRect) -> NSImage? {
        let bounds = content.bounds
        guard let shell = content.bitmapImageRepForCachingDisplay(in: bounds),
              let result = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: shell.pixelsWide, pixelsHigh: shell.pixelsHigh,
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
              ),
              let context = NSGraphicsContext(bitmapImageRep: result) else { return nil }
        content.cacheDisplay(in: bounds, to: shell)
        let frame = NSRect(origin: .zero, size: bounds.size)
        let radius = content.layer?.cornerRadius ?? 0
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(result.pixelsWide) / frame.width,
                                 y: CGFloat(result.pixelsHigh) / frame.height)
        context.cgContext.clear(frame)
        NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius).addClip()
        shell.draw(in: frame)
        if let webImage {
            let border = content.layer?.borderWidth ?? 0
            let inside = frame.insetBy(dx: border, dy: border)
            let insideRadius = max(0, radius - border)
            NSBezierPath(roundedRect: inside, xRadius: insideRadius, yRadius: insideRadius).addClip()
            let y = content.isFlipped ? bounds.maxY - webFrame.maxY : webFrame.minY - bounds.minY
            let destination = NSRect(x: webFrame.minX - bounds.minX, y: y,
                                     width: webFrame.width, height: webFrame.height)
            webImage.draw(in: destination, from: .zero, operation: .sourceOver, fraction: 1)
        }
        result.size = bounds.size
        let image = NSImage(size: bounds.size)
        image.addRepresentation(result)
        return image
    }
}
