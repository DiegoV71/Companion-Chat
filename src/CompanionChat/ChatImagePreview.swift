import AppKit
import WebKit

@MainActor
final class ChatImagePreview {
    static let messageName = "companionImagePreview"

    private weak var window: CompanionPanel?
    private let container: ChatPageContainer
    private let view: WKWebView
    private let originalFrame: NSRect
    private let openFrame: NSRect
    private var transition: Task<Void, Never>?
    private var isDismissing = false

    var sourceWindow: NSWindow? { window }

    init(window: CompanionPanel, screen: NSScreen, view: WKWebView, container: ChatPageContainer) {
        self.window = window
        self.view = view
        self.container = container
        originalFrame = window.frame
        let area = screen.visibleFrame
        let size = NSSize(
            width: min(area.width, max(originalFrame.width, min(area.width * 0.86, 1500))),
            height: min(area.height, max(originalFrame.height, min(area.height * 0.86, 1050)))
        )
        openFrame = NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                           width: size.width, height: size.height)
    }

    func open() {
        isDismissing = false
        window?.frameBeforeImagePreview = originalFrame
        runTransition(to: openFrame, opening: true)
    }

    func dismiss(completion: @escaping () -> Void) {
        guard !isDismissing else { return }
        isDismissing = true
        runTransition(to: originalFrame, opening: false, completion: completion)
    }

    func requestClose() {
        view.callAsyncJavaScript("globalThis.companionCloseImagePreview?.();",
                                 arguments: [:], in: nil, in: .defaultClient, completionHandler: nil)
    }

    func cancel() {
        transition?.cancel()
        transition = nil
        window?.setFrame(originalFrame, display: false)
        window?.frameBeforeImagePreview = nil
        container.endImagePreviewTransition()
        view.callAsyncJavaScript("globalThis.companionCancelImagePreview?.();",
                                 arguments: [:], in: nil, in: .defaultClient, completionHandler: nil)
    }

    private func runTransition(to target: NSRect, opening: Bool, completion: (() -> Void)? = nil) {
        transition?.cancel()
        transition = Task { [weak self] in
            guard !Task.isCancelled, let self, let window else { return }
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let start = window.frame
            let webSize = NSSize(width: max(1, container.bounds.width + target.width - start.width),
                                 height: max(1, container.bounds.height + target.height - start.height))
            container.beginImagePreviewTransition(to: webSize)
            let zoom = view.pageZoom
            async let settled = try? view.callAsyncJavaScript(
                "return await globalThis.companionSettleImagePreview?.(width, height, opening);",
                arguments: ["width": webSize.width / zoom, "height": webSize.height / zoom, "opening": opening],
                in: nil, contentWorld: .defaultClient
            )
            let overlay = container.loadingOverlay
            let opacity = max(overlay.alphaValue, 0.65)
            let duration = opening ? 0.16 : 0.14
            await animate(for: reduceMotion || start == target ? 0 : duration) { progress in
                overlay.alphaValue = opacity + (1 - opacity) * min(1, progress * 5)
                func mix(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * progress }
                window.setFrame(NSRect(
                    x: mix(start.minX, target.minX), y: mix(start.minY, target.minY),
                    width: mix(start.width, target.width), height: mix(start.height, target.height)
                ), display: false)
            }
            guard !Task.isCancelled else { return }

            let didSettle = await settled
            guard !Task.isCancelled else { return }
            if !opening {
                if (didSettle as? Bool) == false {
                    open()
                    return
                }
                await waitForChatPaint()
            }
            guard !Task.isCancelled else { return }
            await animate(for: reduceMotion ? 0 : 0.05) { overlay.alphaValue = 1 - $0 }
            guard !Task.isCancelled else { return }
            container.endImagePreviewTransition()
            if !opening { window.frameBeforeImagePreview = nil }
            transition = nil
            completion?()
        }
    }

    // The DOM can already have its original layout while WebKit is still
    // presenting an empty frame. Sample only a small, in-memory thumbnail.
    private func waitForChatPaint() async {
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = true
        configuration.snapshotWidth = 48
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(450))
        while !Task.isCancelled {
            if let image = try? await view.takeSnapshot(configuration: configuration),
               let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
               let first = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB) {
                // Exclude the header, composer and scrollbar from the content check.
                let inset = bitmap.pixelsHigh / 5
                for y in stride(from: inset, to: bitmap.pixelsHigh - inset, by: 2) {
                    for x in stride(from: 2, to: bitmap.pixelsWide - 2, by: 2) {
                        if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                           abs(pixel.brightnessComponent - first.brightnessComponent) > 0.08 { return }
                    }
                }
            }
            guard ContinuousClock.now < deadline else { return }
            do { try await Task.sleep(for: .milliseconds(32)) } catch { return }
        }
    }

    private func animate(for duration: TimeInterval, update: (CGFloat) -> Void) async {
        guard duration > 0 else { update(1); return }
        let clock = ContinuousClock()
        let started = clock.now
        while !Task.isCancelled {
            let elapsed = started.duration(to: clock.now).components
            let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            let t = min(1, seconds / duration)
            update(t * t * (3 - 2 * t))
            if t >= 1 { return }
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
        }
    }

    static let script = """
    (() => {
        if (!['https://chatgpt.com', 'https://www.chatgpt.com'].includes(location.origin)) return;

        const messages = window.webkit.messageHandlers.companionImagePreview;
        const hero = 'button[data-testid="generated-image-preview"]';
        const thumbnail = 'button[aria-pressed]:has(img)';
        const dialogs = 'dialog[open], [role="dialog"], [aria-modal="true"]';
        const close = 'button[aria-label="Close viewer" i], button[data-testid*="close" i], ' +
            'button[aria-label="Close" i], button[aria-label="Закрыть"], button[aria-label="Schließen"], ' +
            'button[aria-label="Fermer"], button[aria-label="关闭"]';
        let viewer;
        let scrollPosition;
        let generation = 0;
        let thumbnailRequest = 0;
        let coverDeadline;
        let cancelSettle;

        const rendered = node => node.getClientRects().length &&
            getComputedStyle(node).visibility === 'visible' &&
            !node.closest('[hidden], [data-state="closed"], dialog:not([open])');

        function imageIn(dialog) {
            return [...dialog.querySelectorAll('img')].filter(image => {
                const { width, height } = image.getBoundingClientRect();
                return rendered(image) && width >= 64 && height >= 48;
            }).reduce((largest, image) =>
                !largest || image.clientWidth > largest.clientWidth ? image : largest, undefined);
        }

        function findViewer() {
            return [...document.querySelectorAll(dialogs)].find(dialog =>
                rendered(dialog) && dialog.querySelector(close) && imageIn(dialog) &&
                [...dialog.querySelectorAll('button, [role="combobox"]')].some(button =>
                    /^(fit(?: to (?:screen|window))?|вписать|anpassen|ajuster|适应|100%)$/i.test(button.textContent.trim()) ||
                    /zoom|scale/i.test(button.dataset.testid ?? '')));
        }

        function rememberScroll() {
            const scroller = document.querySelector('.thread-scroll-container');
            scrollPosition = scroller && { scroller, top: scroller.scrollTop };
        }

        function update() {
            const next = viewer && rendered(viewer) ? viewer : findViewer();
            if (next === viewer) return;
            const wasOpen = !!viewer;
            const reopening = viewer?.hasAttribute('data-companion-preview-closing');
            uncoverViewer();
            viewer = next;
            generation++;
            if (next) {
                // Replacing a dialog during gallery navigation keeps the current preview.
                if (wasOpen && !reopening) return;
                cancelSettle?.();
                if (!scrollPosition) rememberScroll();
                next.setAttribute('data-companion-preview-covered', '');
                if (!document.getElementById('companion-preview-cover-style')) {
                    const style = document.createElement('style');
                    style.id = 'companion-preview-cover-style';
                    style.textContent = '[data-companion-preview-covered], [data-companion-preview-closing] ' +
                        '{ opacity: 0 !important; }';
                    document.head.append(style);
                }
                clearTimeout(coverDeadline);
                coverDeadline = setTimeout(() => next.removeAttribute('data-companion-preview-covered'), 1800);
            }
            messages.postMessage(!!next);
        }

        function coverClosingViewer() {
            viewer?.setAttribute('data-companion-preview-closing', '');
        }

        globalThis.companionCloseImagePreview = () => {
            const button = viewer?.querySelector(close);
            if (!button || viewer.hasAttribute('data-companion-preview-closing')) return;
            coverClosingViewer();
            button.click();
        };

        window.addEventListener('click', event => {
            const path = event.composedPath();
            if (viewer) {
                if (event.isTrusted && path.includes(viewer.querySelector(close))) {
                    coverClosingViewer();
                    messages.postMessage('closing');
                }
                return;
            }

            // Open the native preview once ChatGPT has selected the thumbnail.
            if (!event.isTrusted || event.button !== 0 || event.metaKey || event.ctrlKey ||
                event.altKey || event.shiftKey) return;
            const tab = path.find(node => node instanceof Element && node.matches(thumbnail));
            if (!tab) return;
            let gallery = tab.parentElement;
            while (gallery && !gallery.querySelector(hero)) {
                if (gallery.matches('[data-response-body], [data-transcript-key]')) return;
                gallery = gallery.parentElement;
            }
            const button = gallery?.querySelector(hero);
            if (!button || gallery.querySelectorAll(hero).length !== 1) return;
            const position = [...gallery.querySelectorAll(thumbnail)].indexOf(tab);
            const scope = gallery.closest('[data-response-body], [data-transcript-key]') ?? gallery;
            const stamp = generation;
            const request = ++thumbnailRequest;
            const deadline = performance.now() + 550;
            function openWhenSelected() {
                if (request !== thumbnailRequest || generation !== stamp || performance.now() >= deadline) return;
                // ChatGPT can replace the hero button when the thumbnail changes.
                const root = gallery.isConnected ? gallery : scope;
                const selected = root.querySelectorAll(thumbnail)[position];
                const currentHero = root.querySelector(hero);
                if (selected?.getAttribute('aria-pressed') === 'true' && currentHero) currentHero.click();
                else requestAnimationFrame(openWhenSelected);
            }
            requestAnimationFrame(openWhenSelected);
        }, true);

        function uncoverViewer() {
            clearTimeout(coverDeadline);
            viewer?.removeAttribute('data-companion-preview-covered');
            viewer?.removeAttribute('data-companion-preview-closing');
        }

        globalThis.companionCancelImagePreview = () => {
            cancelSettle?.();
            scrollPosition = undefined;
            uncoverViewer();
        };

        globalThis.companionSettleImagePreview = (width, height, opening) => new Promise(resolve => {
            cancelSettle?.();
            let frame;
            let lastPosition;
            let restored;
            const deadline = setTimeout(() => finish(true), 500);

            function finish(active) {
                clearTimeout(deadline);
                cancelAnimationFrame(frame);
                cancelSettle = undefined;
                if (!active) return resolve(false);
                if (opening) uncoverViewer();
                else if (!viewer) {
                    restoreScroll();
                    scrollPosition = undefined;
                }
                resolve(opening || !viewer);
            }

            function restoreScroll() {
                if (!scrollPosition) return;
                const { scroller, top } = scrollPosition;
                const current = scroller.isConnected ? scroller : document.querySelector('.thread-scroll-container');
                if (current && current.scrollTop !== top) current.scrollTop = top;
            }

            function settle() {
                const sizeMatches = Math.abs(innerWidth - width) <= 2 && Math.abs(innerHeight - height) <= 2;
                if (opening && sizeMatches && viewer) {
                    const image = imageIn(viewer);
                    if (image && image.complete && image.naturalWidth) {
                        const rect = image.getBoundingClientRect();
                        const position = [rect.x, rect.y, rect.width, rect.height].map(Math.round).join(',');
                        if (position === lastPosition) return finish(true);
                        lastPosition = position;
                    }
                } else if (!opening && sizeMatches && !viewer) {
                    // Give the restored transcript a frame to lay out before the native paint check.
                    restoreScroll();
                    if (restored) return finish(true);
                    restored = true;
                }
                frame = requestAnimationFrame(settle);
            }
            cancelSettle = () => finish(false);
            settle();
        });

        new MutationObserver(update).observe(document, {
            childList: true, subtree: true, attributes: true,
            attributeFilter: ['open', 'class', 'style', 'hidden', 'aria-modal', 'data-state']
        });
        window.addEventListener('load', update, true);
        update();
    })();
    """
}
